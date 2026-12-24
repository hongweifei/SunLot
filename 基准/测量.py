"""基准测量基础设施：环境、构建、计时与峰值内存。"""

from __future__ import annotations

import ctypes
import hashlib
import json
import os
import platform
import re
import shutil
import statistics
import subprocess
import sys
import threading
import time
from pathlib import Path

BENCH_ROOT = Path(__file__).resolve().parent
REPO_ROOT = BENCH_ROOT.parent
sys.path.insert(0, str(REPO_ROOT / "测试"))

from 辅助 import moon_executable, moon_home, resolve_sun, wsl_available, wsl_path  # noqa: E402

RSS_LINE = re.compile(r"__RSS_KB__=(\d+)")
CPU_LINE = re.compile(r"__CPU__=([0-9.]+)\s+([0-9.]+)")


def decode(data: bytes) -> str:
    return data.decode("utf-8", "replace")


def run_cmd(args, *, cwd: Path | None = None, timeout: int = 300):
    return subprocess.run(
        [str(item) for item in args],
        cwd=str(cwd) if cwd is not None else None,
        capture_output=True,
        timeout=timeout,
    )


def summarize(values: list[float], digits: int = 3) -> dict:
    """以中位数作为代表值，同时记录最小值、最大值与次数。"""
    if not values:
        raise ValueError("测量值列表为空。")
    return {
        "中位毫秒": round(float(statistics.median(values)), digits),
        "最小毫秒": round(float(min(values)), digits),
        "最大毫秒": round(float(max(values)), digits),
        "次数": len(values),
    }


class _PeakMemorySampler(threading.Thread):
    """轮询 Windows 进程工作集，记录运行期间的峰值。"""

    def __init__(self, pid: int):
        super().__init__(daemon=True)
        self.pid = pid
        self.peak = 0
        self._stop_event = threading.Event()
        self._handle = None
        self._query = None

    def _open(self) -> bool:
        if os.name != "nt":
            return False
        from ctypes import wintypes

        class PROCESS_MEMORY_COUNTERS_EX(ctypes.Structure):
            _fields_ = [
                ("cb", wintypes.DWORD),
                ("PageFaultCount", wintypes.DWORD),
                ("PeakWorkingSetSize", ctypes.c_size_t),
                ("WorkingSetSize", ctypes.c_size_t),
                ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
                ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                ("PagefileUsage", ctypes.c_size_t),
                ("PeakPagefileUsage", ctypes.c_size_t),
                ("PrivateUsage", ctypes.c_size_t),
            ]

        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        psapi = ctypes.WinDLL("psapi", use_last_error=True)
        kernel32.OpenProcess.restype = wintypes.HANDLE
        process_query_limited = 0x1000
        handle = kernel32.OpenProcess(process_query_limited, False, self.pid)
        if not handle:
            handle = kernel32.OpenProcess(0x0410, False, self.pid)
        if not handle:
            return False
        self._handle = handle
        self._query = psapi.GetProcessMemoryInfo
        self._query.argtypes = [wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD]
        self._query.restype = wintypes.BOOL
        self._times = kernel32.GetProcessTimes
        self._times.argtypes = [
            wintypes.HANDLE,
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_void_p,
            ctypes.c_void_p,
        ]
        self._times.restype = wintypes.BOOL
        self._filetime = wintypes.FILETIME
        self._kernel32 = kernel32
        self._counters = PROCESS_MEMORY_COUNTERS_EX
        self.cpu_ms = 0.0
        return True

    def run(self) -> None:
        if not self._open():
            return
        while not self._stop_event.is_set():
            self.sample()
            time.sleep(0.001)
        self.sample()
        try:
            self._kernel32.CloseHandle(self._handle)
        except Exception:  # noqa: BLE001
            pass

    def sample(self) -> None:
        counters = self._counters()
        counters.cb = ctypes.sizeof(counters)
        ok = self._query(self._handle, ctypes.byref(counters), counters.cb)
        if ok:
            self.peak = max(self.peak, int(counters.PeakWorkingSetSize))
        created = self._filetime()
        exited = self._filetime()
        kernel = self._filetime()
        user = self._filetime()
        if self._times(
            self._handle,
            ctypes.byref(created),
            ctypes.byref(exited),
            ctypes.byref(kernel),
            ctypes.byref(user),
        ):
            ticks = (kernel.dwHighDateTime << 32 | kernel.dwLowDateTime) + (
                user.dwHighDateTime << 32 | user.dwLowDateTime
            )
            self.cpu_ms = ticks / 10000.0

    def stop(self) -> int:
        self._stop_event.set()
        self.join(timeout=2)
        return self.peak


def run_measured(
    args, *, cwd: Path | None = None, timeout: int = 300, env: dict[str, str] | None = None
) -> dict:
    """启动子进程，测量墙钟时间、峰值工作集与进程 CPU 时间。"""
    started = time.perf_counter()
    process = subprocess.Popen(
        [str(item) for item in args],
        cwd=str(cwd) if cwd is not None else None,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    sampler = _PeakMemorySampler(process.pid)
    sampler.start()
    try:
        stdout, stderr = process.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        process.kill()
        process.communicate()
        sampler.stop()
        raise
    elapsed = (time.perf_counter() - started) * 1000.0
    peak = sampler.stop()
    return {
        "毫秒": elapsed,
        "CPU毫秒": sampler.cpu_ms,
        "峰值内存字节": peak if peak > 0 else None,
        "标准输出": stdout,
        "标准错误": stderr,
        "退出码": process.returncode,
    }



def run_wsl_command(
    script: str,
    *,
    work: Path,
    timeout: int = 300,
) -> dict:
    """在 WSL 中执行脚本，用 GNU time 记录墙钟、CPU 与峰值常驻内存。"""
    wsl = shutil.which("wsl.exe") or shutil.which("wsl")
    if not wsl:
        raise RuntimeError("环境缺少 wsl.exe，无法执行 Linux 命令。")
    work.mkdir(parents=True, exist_ok=True)
    stdout_path = work / "命令输出.txt"
    stderr_path = work / "命令错误.txt"
    stdout_path.unlink(missing_ok=True)
    stderr_path.unlink(missing_ok=True)
    stdout_wsl = wsl_path(stdout_path)
    stderr_wsl = wsl_path(stderr_path)
    command = (
        "/usr/bin/time -f '__RSS_KB__=%M __CPU__=%U %S' "
        "bash -lc "
        + _quote(script)
        + " > "
        + _quote(stdout_wsl)
        + " 2> "
        + _quote(stderr_wsl)
    )
    started = time.perf_counter()
    completed = subprocess.run(
        [wsl, "-e", "bash", "-lc", command],
        capture_output=True,
        timeout=timeout,
    )
    elapsed = (time.perf_counter() - started) * 1000.0
    stderr_text = decode(stderr_path.read_bytes()) if stderr_path.is_file() else ""
    peak = None
    cpu_ms = 0.0
    kept_lines = []
    for line in stderr_text.splitlines():
        match = RSS_LINE.search(line)
        if match:
            peak = int(match.group(1)) * 1024
            cpu_parts = CPU_LINE.search(line)
            if cpu_parts:
                cpu_ms = (
                    float(cpu_parts.group(1)) + float(cpu_parts.group(2))
                ) * 1000.0
        else:
            kept_lines.append(line)
    return {
        "毫秒": elapsed,
        "CPU毫秒": cpu_ms,
        "峰值内存字节": peak,
        "标准输出": stdout_path.read_bytes() if stdout_path.is_file() else b"",
        "标准错误": ("\n".join(kept_lines) + ("\n" if kept_lines else "")).encode("utf-8"),
        "退出码": completed.returncode,
    }


def moon_env() -> dict[str, str]:
    env = dict(os.environ)
    env["MOON_HOME"] = str(moon_home())
    return env



def run_native(program: Path, timeout: int = 300) -> dict:
    return run_measured([program], timeout=timeout)


def run_wsl_measured(program: Path, work: Path, timeout: int = 300) -> dict:
    """在 WSL 中启动 Linux 产物，用 GNU time 读取峰值常驻内存。"""
    wsl = shutil.which("wsl.exe") or shutil.which("wsl")
    if not wsl:
        raise RuntimeError("环境缺少 wsl.exe，无法运行 Linux 目标。")
    stdout_path = work / "运行输出.txt"
    stderr_path = work / "运行错误.txt"
    stdout_path.unlink(missing_ok=True)
    stderr_path.unlink(missing_ok=True)
    program_wsl = wsl_path(program)
    stdout_wsl = wsl_path(stdout_path)
    stderr_wsl = wsl_path(stderr_path)
    command = (
        "chmod +x "
        + _quote(program_wsl)
        + " && /usr/bin/time -f '__RSS_KB__=%M __CPU__=%U %S' "
        + _quote(program_wsl)
        + " > "
        + _quote(stdout_wsl)
        + " 2> "
        + _quote(stderr_wsl)
    )
    started = time.perf_counter()
    completed = subprocess.run(
        [wsl, "-e", "bash", "-lc", command],
        capture_output=True,
        timeout=timeout,
    )
    elapsed = (time.perf_counter() - started) * 1000.0
    stderr_text = decode(stderr_path.read_bytes()) if stderr_path.is_file() else ""
    peak = None
    cpu_ms = 0.0
    kept_lines = []
    for line in stderr_text.splitlines():
        match = RSS_LINE.search(line)
        if match:
            peak = int(match.group(1)) * 1024
            cpu_parts = CPU_LINE.search(line)
            if cpu_parts:
                cpu_ms = (float(cpu_parts.group(1)) + float(cpu_parts.group(2))) * 1000.0
        else:
            kept_lines.append(line)
    return {
        "毫秒": elapsed,
        "CPU毫秒": cpu_ms,
        "峰值内存字节": peak,
        "标准输出": stdout_path.read_bytes() if stdout_path.is_file() else b"",
        "标准错误": ("\n".join(kept_lines) + ("\n" if kept_lines else "")).encode("utf-8"),
        "退出码": completed.returncode,
    }


def _quote(value: str) -> str:
    return "'" + value.replace("'", "'\\''") + "'"


def tool_version(text: str) -> str:
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    return lines[0] if lines else ""



def _wsl_environment() -> dict:
    if not wsl_available():
        return {}
    wsl = shutil.which("wsl.exe") or shutil.which("wsl")
    script = (
        "source /etc/os-release 2>/dev/null; echo OS=$PRETTY_NAME; "
        "echo KERNEL=$(uname -r); echo ARCH=$(uname -m); "
        "echo GCC=$(gcc --version 2>/dev/null | head -1); "
        "echo MOON=$($HOME/.moon/bin/moon --version 2>/dev/null | head -1); "
        "echo MOONC=$($HOME/.moon/bin/moonc -v 2>/dev/null | head -1)"
    )
    try:
        completed = subprocess.run(
            [wsl, "-e", "bash", "-lc", script],
            capture_output=True,
            timeout=60,
        )
    except (OSError, subprocess.TimeoutExpired):
        return {}
    text = decode(completed.stdout + completed.stderr)
    result = {}
    for line in text.splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        if key in ("OS", "KERNEL", "ARCH", "GCC", "MOON", "MOONC"):
            result[key] = value.strip()
    return result



def environment(sun: Path | None = None) -> dict:
    """记录复现基准所需的环境信息。"""
    sun = sun or resolve_sun()
    sun_version = run_cmd([sun, "version"], timeout=60)
    moon_path = ""
    moon_text = ""
    try:
        moon_exe = moon_executable()
        moon_path = str(moon_exe)
        moon_version = run_cmd([moon_exe, "version", "--all"], timeout=60)
        moon_text = decode(moon_version.stdout + moon_version.stderr)
    except (RuntimeError, OSError) as exc:
        moon_text = "工具链不可用：" + str(exc)
    git_head = run_cmd(["git", "rev-parse", "HEAD"], cwd=REPO_ROOT, timeout=60)
    git_status = run_cmd(["git", "status", "--porcelain"], cwd=REPO_ROOT, timeout=60)
    sun_bytes = sun.stat().st_size if sun.is_file() else 0
    sun_digest = ""
    if sun.is_file():
        sun_digest = hashlib.sha256(sun.read_bytes()).hexdigest()
    version_text = decode(sun_version.stdout + sun_version.stderr)
    moonc = ""
    for line in moon_text.splitlines():
        if line.startswith("moonc "):
            moonc = line.strip()
            break
    build_id = ""
    for line in version_text.splitlines():
        if line.startswith("构建标识："):
            build_id = line.split("：", 1)[1].strip()
    return {
        "生成时间": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "操作系统": platform.platform(),
        "系统": platform.system(),
        "架构": platform.machine(),
        "处理器": platform.processor() or os.environ.get("PROCESSOR_IDENTIFIER", ""),
        "逻辑处理器": os.cpu_count() or 0,
        "Python": platform.python_version(),
        "MoonBit": tool_version(moon_text),
        "moonc": moonc,
        "moon路径": moon_path,
        "sun路径": str(sun),
        "sun字节": sun_bytes,
        "sun摘要": sun_digest,
        "编译器来源": "SUN_BIN 指定" if os.environ.get("SUN_BIN") else "仓库默认构建",
        "sun版本": tool_version(version_text),
        "构建标识": build_id,
        "提交": decode(git_head.stdout).strip(),
        "工作区": "干净" if not decode(git_status.stdout).strip() else "有改动",
        "WSL": wsl_available(),
        "WSL环境": _wsl_environment(),
    }


def fingerprint(environment_data: dict) -> str:
    return environment_data["系统"] + "/" + environment_data["架构"]


def load_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path: Path, data: dict) -> None:
    path.write_text(
        json.dumps(data, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
