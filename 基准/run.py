#!/usr/bin/env python3
"""SunLot 基准套件：按编译器与语法形式组合测量编译、产物、运行与内存。"""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from pathlib import Path

BENCH_ROOT = Path(__file__).resolve().parent
REPO_ROOT = BENCH_ROOT.parent
sys.path.insert(0, str(BENCH_ROOT))
sys.path.insert(0, str(REPO_ROOT / "测试"))

import 测量  # noqa: E402
from 辅助 import emit_result, moon_executable  # noqa: E402

WORK_ROOT = BENCH_ROOT / "target" / f"工作-{os.getpid()}"
DEFAULT_BASELINE = BENCH_ROOT / "基线.json"
PROFILE = "release"
SCHEMA_VERSION = 1
TARGETS = ("windows-x86_64", "linux-x86_64")
TARGET_NAMES = {"windows-x86_64": "Windows x86_64", "linux-x86_64": "Linux x86_64"}
COMPILERS = ("moonc", "sun")
BACKENDS = ("C", "native", "SunLot 原生")
BUILD_MODES = ("release", "debug")
SURFACES = ("mbt", "sun")
COMPILER_NAMES = {
    "moonc": "MoonBit 官方编译器（moon/moonc）",
    "sun": "SunLot 编译器（sun）",
}
BACKEND_KEYS = {"C": "c", "native": "native"}
SURFACE_NAMES = {"mbt": "MoonBit 语法", "sun": "中文语法"}
COMPILER_DOCS = {
    "moonc": "MoonBit 官方编译器，按 C 后端与 native 后端区分。",
    "sun": "SunLot 一体化编译器。",
}
BACKEND_DOCS = {
    "MoonBit C 后端 release": "官方 C 后端 release 构建，作为优化参考基准。",
    "MoonBit native 后端 debug": "官方新 native 后端 debug 构建，与 C 后端 debug 对照。",
    "MoonBit C 后端 debug": "官方 C 后端 debug 构建，与 native 后端 debug 对照。",
    "SunLot 原生后端 release": "SunLot 自带原生后端 release 构建。",
}
BACKEND_NOTE = (
    "MoonBit 官方新 native 后端当前仅在 debug 构建可用；release 构建固定使用 C 后端，"
    "MOONBIT_NEW_NATIVE=1 在 release 下仍生成 C 源码并调用系统 C 编译器。"
)
SURFACE_DOCS = {
    "mbt": "MoonBit 语法源码（.mbt）。",
    "sun": "中文语法源码（.sun）。",
}

THRESHOLDS = {
    "编译毫秒": {"相对": 2.00, "绝对": 500.0},
    "编译CPU毫秒": {"相对": 0.80, "绝对": 200.0},
    "产物字节": {"相对": 0.05, "绝对": 0.0},
    "运行毫秒": {"相对": 2.00, "绝对": 200.0},
    "运行CPU毫秒": {"相对": 0.80, "绝对": 60.0},
    "启动退出毫秒": {"相对": 2.00, "绝对": 200.0},
    "峰值内存字节": {"相对": 0.30, "绝对": 32 * 1024 * 1024},
    "吞吐次数每秒": {"相对": 0.80, "绝对": 1000.0},
}
THRESHOLD_TEXT = {
    "编译毫秒": "相对 200% 或 500 毫秒",
    "编译CPU毫秒": "相对 80% 或 200 毫秒",
    "产物字节": "相对 5%",
    "运行毫秒": "相对 200% 或 200 毫秒",
    "运行CPU毫秒": "相对 80% 或 60 毫秒",
    "启动退出毫秒": "相对 200% 或 200 毫秒",
    "峰值内存字节": "相对 30% 或 32 MiB",
    "吞吐次数每秒": "相对 80% 或 1000 次每秒",
}
UNAVAILABLE_METRICS = {
    "分配次数": "运行库未向用户程序导出分配计数接口，程序外部无法读取真实分配次数。",
    "释放次数": "运行库未向用户程序导出释放计数接口，程序外部无法读取真实释放次数。",
    "周期回收次数": "周期回收器尚未接入生成代码的候选登记，语言层没有可触发的回收入口。",
}
DIAGNOSTIC_CODE = re.compile(r'"code"\s*:\s*"([A-Z]{2}\d+)"')


@dataclass(frozen=True)
class Combo:
    compiler: str
    backend: str
    build_mode: str
    surface: str

    @property
    def key(self) -> str:
        if self.compiler == "moonc":
            return f"moonc-{self.backend}/{self.build_mode}/{self.surface}"
        return f"{self.compiler}/{self.surface}"

    @property
    def display(self) -> str:
        if self.compiler == "moonc":
            return (
                f"MoonBit {self.backend} 后端 {self.build_mode} × "
                f"{SURFACE_NAMES[self.surface]}"
            )
        return f"SunLot {self.backend} {self.build_mode} × {SURFACE_NAMES[self.surface]}"

    @property
    def backend_doc(self) -> str:
        if self.compiler == "moonc":
            return BACKEND_DOCS[f"MoonBit {self.backend} 后端 {self.build_mode}"]
        return BACKEND_DOCS[f"SunLot 原生后端 {self.build_mode}"]

    @property
    def build_command(self) -> str:
        if self.compiler == "moonc":
            flag = "--release" if self.build_mode == "release" else "--debug"
            env = "0" if self.backend == "C" else "1"
            return (
                f"MOONBIT_NEW_NATIVE={env} moon build {flag} "
                "--target native --quiet --target-dir _build"
            )
        return "sun build --backend 原生 --target <目标> --profile release"


# 固定顺序：MoonBit 组合在前且 debug 在 release 之前，C 后端两组合相邻；
# SunLot 组合在后，mbt 在 sun 之前。
COMBOS: tuple[Combo, ...] = (
    Combo("moonc", "native", "debug", "mbt"),
    Combo("moonc", "C", "debug", "mbt"),
    Combo("moonc", "C", "release", "mbt"),
    Combo("sun", "SunLot 原生", "release", "mbt"),
    Combo("sun", "SunLot 原生", "release", "sun"),
)
COMBO_BY_KEY = {combo.key: combo for combo in COMBOS}
COMBO_KEYS = tuple(combo.key for combo in COMBOS)


def select_combos(
    compilers: list[str],
    surfaces: list[str],
    combo_keys: list[str] | None = None,
) -> list[Combo]:
    """按固定顺序选择组合：MoonBit 组合优先，其中 debug 在 release 之前，C 组合相邻。"""
    wanted_compilers = set(compilers)
    wanted_surfaces = set(surfaces)
    wanted_keys = set(combo_keys) if combo_keys else None
    if wanted_keys is not None:
        unknown = [key for key in combo_keys if key not in COMBO_BY_KEY]
        if unknown:
            raise ValueError(
                "无效组合："
                + "、".join(unknown)
                + "；可用组合为 "
                + "、".join(COMBO_KEYS)
                + "。"
            )
    selected = [
        combo
        for combo in COMBOS
        if combo.compiler in wanted_compilers
        and combo.surface in wanted_surfaces
        and (wanted_keys is None or combo.key in wanted_keys)
    ]
    if not selected:
        requested = (
            "、".join(combo_keys)
            if combo_keys
            else "、".join(
                f"{compiler}/{surface}"
                for compiler in compilers
                for surface in surfaces
            )
        )
        available = "、".join(COMBO_KEYS)
        raise ValueError(
            f"无效组合：{requested}；可用组合为 {available}。"
            "MoonBit 官方组合按后端与构建模式区分，中文语法由 SunLot 编译器编译。"
        )
    return selected


def combo_metadata(combo: Combo) -> dict:
    return {
        "键": combo.key,
        "编译器": COMPILER_NAMES[combo.compiler],
        "后端": combo.backend,
        "构建模式": combo.build_mode,
        "语法形式": SURFACE_NAMES[combo.surface],
        "标签": combo.display,
        "构建命令": combo.build_command,
        "说明": combo.backend_doc,
    }


@dataclass(frozen=True)
class Sample:
    key: str
    purpose: str
    unit: str
    units: int
    expected: str
    allow_unavailable_codes: tuple[str, ...] = ()
    uncovered: str = ""


SAMPLES: tuple[Sample, ...] = (
    Sample(
        key="启动",
        purpose="进程启动、一次输出与退出",
        unit="次",
        units=1,
        expected="基准启动\n",
    ),
    Sample(
        key="文本",
        purpose="文本拼接与长度读取",
        unit="拼接",
        units=2500,
        expected="27500\n",
    ),
    Sample(
        key="数组",
        purpose="动态表的四槽下标读取与写入",
        unit="循环",
        units=5_000_000,
        expected="799960000\n",
    ),
    Sample(
        key="映射",
        purpose="文本键整数映射的写入与读取",
        unit="循环",
        units=1_500_000,
        expected="4500000\n",
    ),
    Sample(
        key="记录",
        purpose="记录的分配与字段读取",
        unit="记录",
        units=50_000,
        expected="399980000\n",
    ),
    Sample(
        key="引用计数",
        purpose="记录别名共享与自动保留、释放",
        unit="对象",
        units=30_000,
        expected="899970000\n",
    ),
    Sample(
        key="函数调用",
        purpose="递归函数调用与循环调度",
        unit="轮",
        units=2000,
        expected="13530000\n",
    ),
    Sample(
        key="闭包",
        purpose="函数值创建与间接调用",
        unit="调用",
        units=1,
        expected="25\n",
        allow_unavailable_codes=("SI1002",),
    ),
    Sample(
        key="周期回收",
        purpose="周期候选登记、试删与回收",
        unit="轮",
        units=1,
        expected="",
        uncovered="运行库周期回收接口未进入用户包名称解析，语言层无法构造可回收的周期对象。",
    ),
)


def _expected_for(sample: Sample, combo: Combo) -> str:
    return sample.expected


def _project_dir(sample: Sample, combo: Combo, target: str) -> Path:
    backend = BACKEND_KEYS.get(combo.backend, "sunlot")
    return WORK_ROOT / (
        f"{sample.key}-{combo.compiler}-{backend}-{combo.build_mode}-"
        f"{combo.surface}-{target}"
    )


def _source_path(sample: Sample, combo: Combo) -> Path:
    return BENCH_ROOT / "样本" / sample.key / f"程序.{combo.surface}"


def _prepare_project(sample: Sample, combo: Combo, target: str) -> Path | None:
    source = _source_path(sample, combo)
    if not source.is_file():
        return None
    project = _project_dir(sample, combo, target)
    if project.exists():
        shutil.rmtree(project)
    if combo.compiler == "sun":
        (project / "src").mkdir(parents=True)
        (project / "sun.mod").write_text(
            '# 模块清单\n[模块]\n名称 = "基准样本"\n版本 = "0.1.0"\n许可证 = "Apache-2.0"\n',
            encoding="utf-8",
        )
        (project / "src" / "sun.pkg").write_text(
            '# 包清单\n[包]\n类型 = "可执行"\n', encoding="utf-8"
        )
        shutil.copyfile(source, project / "src" / f"main.{combo.surface}")
        return project
    (project / "cmd" / "main").mkdir(parents=True)
    (project / "moon.mod").write_text(
        'name = "sunlot_bench"\nversion = "0.1.0"\nlicense = "Apache-2.0"\n',
        encoding="utf-8",
    )
    (project / "cmd" / "main" / "moon.pkg").write_text(
        'pkgtype(kind: "executable")\n', encoding="utf-8"
    )
    shutil.copyfile(source, project / "cmd" / "main" / "main.mbt")
    return project


def _magic_ok(path: Path, target: str) -> bool:
    try:
        head = path.read_bytes()[:4]
    except OSError:
        return False
    if target.startswith("windows-"):
        return head[:2] == b"MZ"
    return head == b"\x7fELF"


def _artifact(project: Path, target: str, combo: Combo) -> Path | None:
    if combo.compiler == "moonc":
        base = (
            project
            / "_build"
            / "native"
            / combo.build_mode
            / "build"
            / "cmd"
            / "main"
        )
        for name in ("main.exe", "main", "src.exe", "src"):
            direct = base / name
            if direct.is_file() and _magic_ok(direct, target):
                return direct
        root = project / "_build" / "native" / combo.build_mode / "build"
        if not root.is_dir():
            return None
        candidates = []
        for path in root.rglob("*"):
            if not path.is_file():
                continue
            if path.suffix in (".o", ".obj", ".a", ".lib", ".so", ".dll", ".exp"):
                continue
            if path.name in ("main", "main.exe", "src", "src.exe") and _magic_ok(
                path, target
            ):
                candidates.append(path)
        candidates.sort(key=lambda item: item.as_posix())
        return candidates[0] if candidates else None
    root = project / "_build" / target
    if not root.is_dir():
        return None
    candidates = []
    for path in root.rglob("*"):
        if path.is_file() and _magic_ok(path, target):
            candidates.append(path)
    if not candidates:
        return None
    candidates.sort(key=lambda item: (("bin" not in item.parts), item.as_posix()))
    return candidates[0]


def _build_sun(sun: Path, project: Path, target: str, timeout: int):
    try:
        outcome = 测量.run_measured(
            [
                sun,
                "build",
                "--backend",
                "原生",
                "--target",
                target,
                "--profile",
                PROFILE,
            ],
            cwd=project,
            timeout=timeout,
        )
    except OSError as exc:
        return 1, f"无法启动编译器：{exc}", [], 0.0, 0.0
    except subprocess.TimeoutExpired:
        return 1, f"构建超时（{timeout} 秒）", [], 0.0, 0.0
    text = 测量.decode(outcome["标准输出"] + outcome["标准错误"])
    codes = []
    for code in DIAGNOSTIC_CODE.findall(text):
        if code not in codes:
            codes.append(code)
    return outcome["退出码"], text, codes, outcome["毫秒"], outcome["CPU毫秒"]


def _build_moon(combo: Combo, project: Path, target: str, timeout: int):
    flag = "--release" if combo.build_mode == "release" else "--debug"
    env_value = "0" if combo.backend == "C" else "1"
    build_args = ["build", flag, "--target", "native", "--quiet", "--target-dir", "_build"]
    try:
        if target.startswith("windows-"):
            moon_exe = moon_executable()
            env = 测量.moon_env()
            env["MOONBIT_NEW_NATIVE"] = env_value
            outcome = 测量.run_measured(
                [moon_exe, *build_args],
                cwd=project,
                timeout=timeout,
                env=env,
            )
        else:
            args_text = " ".join(build_args)
            script = (
                'export PATH="$HOME/.moon/bin:$PATH"; cd '
                + 测量._quote(测量.wsl_path(project))
                + f" && MOONBIT_NEW_NATIVE={env_value} moon {args_text}"
            )
            outcome = 测量.run_wsl_command(
                script, work=project / "_构建日志", timeout=timeout
            )
    except (OSError, RuntimeError) as exc:
        return 1, f"无法启动 moon 工具链：{exc}", [], 0.0, 0.0
    except subprocess.TimeoutExpired:
        return 1, f"构建超时（{timeout} 秒）", [], 0.0, 0.0
    text = 测量.decode(outcome["标准输出"] + outcome["标准错误"])
    return outcome["退出码"], text, [], outcome["毫秒"], outcome["CPU毫秒"]


def _moon_backend_evidence(project: Path, combo: Combo) -> tuple[bool, str, dict]:
    """核验官方构建产物：C 后端生成 C 源码，native 后端直接生成目标文件。"""
    build_root = project / "_build"
    c_files = sorted(
        path.relative_to(build_root).as_posix()
        for path in build_root.rglob("*.c")
        if path.is_file()
    )
    object_files = sorted(
        path.relative_to(build_root).as_posix()
        for path in build_root.rglob("*")
        if path.is_file() and path.suffix in (".o", ".obj")
    )
    evidence = {
        "C源文件数": len(c_files),
        "C源文件": c_files[:5],
        "对象文件数": len(object_files),
        "对象文件": object_files[:5],
    }
    if combo.backend == "C":
        if not c_files:
            return False, "C 后端构建未生成 C 源文件，后端证据不符。", evidence
        return True, "", evidence
    if c_files:
        return False, "native 后端构建出现 C 源文件，后端证据不符。", evidence
    if not object_files:
        return False, "native 后端构建未生成对象文件，后端证据不符。", evidence
    return True, "", evidence


def _build(sun: Path, combo: Combo, project: Path, target: str, timeout: int):
    if combo.compiler == "sun":
        return _build_sun(sun, project, target, timeout)
    return _build_moon(combo, project, target, timeout)


def _compiler_copy(sun: Path) -> Path:
    """固定本次测量使用的编译器文件，避免外部重建替换可执行文件。"""
    name = "sun.exe" if os.name == "nt" else "sun"
    target = WORK_ROOT / name
    shutil.copyfile(sun, target)
    try:
        os.chmod(target, 0o755)
    except OSError:
        pass
    return target


def _moon_probe(combo: Combo, target: str, timeout: int) -> tuple[bool, str]:
    backend = BACKEND_KEYS[combo.backend]
    project = WORK_ROOT / f"moonc最小复现-{backend}-{combo.build_mode}-{target}"
    if project.exists():
        shutil.rmtree(project)
    (project / "cmd" / "main").mkdir(parents=True)
    (project / "moon.mod").write_text(
        'name = "sunlot_bench_probe"\nversion = "0.1.0"\nlicense = "Apache-2.0"\n',
        encoding="utf-8",
    )
    (project / "cmd" / "main" / "moon.pkg").write_text(
        'pkgtype(kind: "executable")\n', encoding="utf-8"
    )
    (project / "cmd" / "main" / "main.mbt").write_text(
        'fn main { println("ok") }\n', encoding="utf-8"
    )
    returncode, text, _, _, _ = _build_moon(combo, project, target, timeout)
    if returncode != 0:
        reason = _moon_reason(text)
        return False, reason
    if _artifact(project, target, combo) is None:
        return False, "MoonBit 官方编译器构建完成但未找到目标产物。"
    ok, reason, _ = _moon_backend_evidence(project, combo)
    if not ok:
        return False, reason
    return True, ""


def _moon_reason(text: str) -> str:
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    for line in lines:
        if "no system C compiler" in line or "Failed to set C compiler" in line:
            return "WSL 环境缺少 C 编译器：" + line
        if "command not found" in line:
            return "WSL 环境未找到 moon 命令：" + line
    if not lines:
        return "MoonBit 官方编译器不可用（无诊断输出）。"
    return "MoonBit 官方编译器不可用：" + " ".join(lines[-3:])[:300]


def resolve_concurrency(value: str, mode: str, cpu_count: int) -> int:
    """解析并发度：严格测量固定串行，验证模式 auto 取 1～4。"""
    if value == "auto":
        if mode == "严格":
            return 1
        return min(4, max(1, cpu_count))
    try:
        number = int(value)
    except ValueError as exc:
        raise ValueError("--并发 应为 auto 或正整数。") from exc
    if number < 1:
        raise ValueError("--并发 至少为 1。")
    if mode == "严格" and number != 1:
        raise ValueError("严格测量模式要求 --并发 1；快速并发验证请使用 --模式 验证。")
    return number


def _decode_output(text: str) -> bytes:
    if not text:
        return b""
    return base64.b64decode(text)


def _linux_driver_dir() -> Path:
    return BENCH_ROOT


def _run_wsl_driver(config: dict, project: Path, timeout: int) -> tuple[dict | None, str]:
    wsl = shutil.which("wsl.exe") or shutil.which("wsl")
    if not wsl:
        return None, "环境缺少 wsl.exe，无法执行 Linux 驱动。"
    config_path = project / "_wsl_config.json"
    result_path = project / "_wsl_result.json"
    config["output"] = 测量.wsl_path(result_path)
    config_path.write_text(
        json.dumps(config, ensure_ascii=False), encoding="utf-8"
    )
    result_path.unlink(missing_ok=True)
    command = [
        wsl,
        "-e",
        "python3",
        测量.wsl_path(_linux_driver_dir() / "WSL驱动.py"),
        测量.wsl_path(config_path),
    ]
    try:
        completed = subprocess.run(
            command,
            capture_output=True,
            timeout=max(60, timeout * 4 + 120),
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        return None, f"WSL 驱动执行失败：{exc}"
    if completed.returncode != 0:
        detail = 测量.decode(completed.stderr + completed.stdout).strip()
        return None, "WSL 驱动返回非零：" + detail[-300:]
    if not result_path.is_file():
        return None, "WSL 驱动未生成结果文件。"
    try:
        data = json.loads(result_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return None, f"WSL 驱动结果无法解析：{exc}"
    return data, ""


def _evaluate_linux_runs(
    sample: Sample,
    combo: Combo,
    runs: list[dict],
    warmups: int,
    repeats: int,
    timeout: int,
    verbose: bool,
):
    expected = _expected_for(sample, combo)
    needed = warmups + repeats
    if len(runs) < needed:
        return None, "Linux 运行记录不足：" + str(len(runs)) + "/" + str(needed)
    for index, outcome in enumerate(runs[:warmups]):
        if outcome.get("timed_out"):
            return None, f"预热运行超时（{timeout} 秒）"
        if outcome.get("returncode") != 0:
            return None, "预热运行失败：退出码=" + str(outcome.get("returncode"))
    run_values: list[float] = []
    run_cpu_values: list[float] = []
    peaks: list[int | None] = []
    for outcome in runs[warmups:needed]:
        if outcome.get("timed_out"):
            return None, f"运行超时（{timeout} 秒）"
        stdout = 测量.decode(_decode_output(outcome.get("stdout", "")))
        stderr = 测量.decode(_decode_output(outcome.get("stderr", ""))).strip()
        if outcome.get("returncode") != 0:
            return None, f"Linux 运行退出码={outcome.get('returncode')} 标准错误={stderr[:200]!r}"
        normalized = stdout.replace("\r\n", "\n")
        if normalized != expected:
            return None, f"输出不符：期望 {expected!r}，实际 {stdout!r}"
        if stderr:
            return None, "标准错误非空：" + stderr[:200]
        run_values.append(float(outcome.get("wall_ms", 0.0)))
        cpu_ms = float(outcome.get("cpu_ms", 0.0))
        if cpu_ms > 0:
            run_cpu_values.append(cpu_ms)
        rss = int(outcome.get("maxrss_bytes", 0) or 0)
        peaks.append(rss if rss > 0 else None)
        if verbose:
            print(
                f"    {sample.key}/{combo.key}/linux 运行 "
                f"{outcome.get('wall_ms', 0.0):.3f} 毫秒，峰值 {rss}"
            )
    return (run_values, run_cpu_values, peaks), ""


def _metrics_from_values(
    sample: Sample,
    combo: Combo,
    compile_values: list[float],
    compile_cpu_values: list[float],
    compile_evidence: list[dict],
    run_values: list[float],
    run_cpu_values: list[float],
    peaks: list[int | None],
    artifact: Path,
) -> dict:
    peak = None
    known_peaks = [value for value in peaks if value]
    if known_peaks:
        peak = int(statistics.median(known_peaks))
    run_summary = 测量.summarize(run_values)
    compile_summary = 测量.summarize(compile_values)
    if compile_cpu_values:
        compile_summary["CPU中位毫秒"] = round(
            float(statistics.median(compile_cpu_values)), 3
        )
    if run_cpu_values:
        run_summary["CPU中位毫秒"] = round(
            float(statistics.median(run_cpu_values)), 3
        )
    throughput = sample.units / (run_summary["中位毫秒"] / 1000.0)
    metrics = {
        "编译": compile_summary,
        "产物字节": artifact.stat().st_size,
        "运行": run_summary,
        "峰值内存字节": peak,
        "吞吐次数每秒": round(throughput, 3),
        "单位": sample.unit,
        "每次执行单位数": sample.units,
    }
    if compile_evidence:
        metrics["后端验证"] = compile_evidence[-1]
    if sample.key == "启动":
        metrics["启动退出毫秒"] = run_summary["中位毫秒"]
    return metrics


def _measure_linux_combo(
    sun: Path,
    sample: Sample,
    combo: Combo,
    target: str,
    project: Path,
    repeats: int,
    warmups: int,
    timeout: int,
    verbose: bool,
):
    compile_values: list[float] = []
    compile_cpu_values: list[float] = []
    compile_evidence: list[dict] = []
    artifact: Path | None = None
    if combo.compiler == "sun":
        last_text = ""
        for _ in range(repeats):
            shutil.rmtree(project / "_build", ignore_errors=True)
            returncode, last_text, codes, elapsed, cpu_ms = _build_sun(
                sun, project, target, timeout
            )
            if cpu_ms > 0:
                compile_cpu_values.append(cpu_ms)
            if returncode != 0:
                blocked = codes and all(
                    code in sample.allow_unavailable_codes for code in codes
                )
                if not compile_values and blocked:
                    reason = "编译不可用（诊断码 " + "、".join(codes) + "）"
                    return None, reason, True
                return None, "编译失败：" + _short(last_text), False
            artifact = _artifact(project, target, combo)
            if artifact is None:
                return None, "编译成功但未找到目标产物。", False
            compile_values.append(elapsed)
        if artifact is None:
            return None, "没有可用产物。", False
        config = {
            "mode": "run",
            "project": 测量.wsl_path(project),
            "artifact_rel": artifact.relative_to(project).as_posix(),
            "warmups": warmups,
            "repeats": repeats,
            "timeout": timeout,
        }
        data, error = _run_wsl_driver(config, project, timeout)
        if data is None:
            return None, error, False
        if data.get("error"):
            return None, "Linux 驱动失败：" + str(data["error"]), False
        runs = list(data.get("runs", []))
        evaluated, error = _evaluate_linux_runs(
            sample, combo, runs, warmups, repeats, timeout, verbose
        )
        if evaluated is None:
            return None, error, False
        run_values, run_cpu_values, peaks = evaluated
        metrics = _metrics_from_values(
            sample,
            combo,
            compile_values,
            compile_cpu_values,
            compile_evidence,
            run_values,
            run_cpu_values,
            peaks,
            artifact,
        )
        return metrics, "", False
    flag = "--release" if combo.build_mode == "release" else "--debug"
    env_value = "0" if combo.backend == "C" else "1"
    candidates = []
    for name in ("main.exe", "main", "src.exe", "src"):
        candidates.append(
            f"_build/native/{combo.build_mode}/build/cmd/main/{name}"
        )
    config = {
        "mode": "moon",
        "project": 测量.wsl_path(project),
        "build_argv": [
            "moon",
            "build",
            flag,
            "--target",
            "native",
            "--quiet",
            "--target-dir",
            "_build",
        ],
        "build_env": {"MOONBIT_NEW_NATIVE": env_value},
        "builds": repeats,
        "artifact_candidates": candidates,
        "warmups": warmups,
        "repeats": repeats,
        "timeout": timeout,
    }
    data, error = _run_wsl_driver(config, project, timeout)
    if data is None:
        return None, error, False
    builds = list(data.get("builds", []))
    if len(builds) < repeats:
        failed_text = ""
        if builds:
            failed_text = 测量.decode(
                _decode_output(builds[-1].get("stderr", ""))
            ).strip()
        return None, "Linux 构建记录不足：" + str(len(builds)) + "/" + str(repeats) + " " + failed_text[-200:], False
    for index, outcome in enumerate(builds[:repeats]):
        if outcome.get("timed_out"):
            return None, f"Linux 构建超时（{timeout} 秒）", False
        if outcome.get("returncode") != 0:
            detail = 测量.decode(_decode_output(outcome.get("stderr", ""))).strip()
            return None, "Linux 构建失败：" + detail[-200:], False
        compile_values.append(float(outcome.get("wall_ms", 0.0)))
        cpu_ms = float(outcome.get("cpu_ms", 0.0))
        if cpu_ms > 0:
            compile_cpu_values.append(cpu_ms)
    artifact = _artifact(project, target, combo)
    if artifact is None:
        return None, "Linux 构建成功但未找到 ELF 产物。", False
    ok, reason, evidence = _moon_backend_evidence(project, combo)
    if not ok:
        return None, reason, False
    compile_evidence.append(evidence)
    if data.get("error"):
        return None, "Linux 驱动失败：" + str(data["error"]), False
    runs = list(data.get("runs", []))
    evaluated, error = _evaluate_linux_runs(
        sample, combo, runs, warmups, repeats, timeout, verbose
    )
    if evaluated is None:
        return None, error, False
    run_values, run_cpu_values, peaks = evaluated
    metrics = _metrics_from_values(
        sample,
        combo,
        compile_values,
        compile_cpu_values,
        compile_evidence,
        run_values,
        run_cpu_values,
        peaks,
        artifact,
    )
    return metrics, "", False


def _measure_combo(
    sun: Path,
    sample: Sample,
    combo: Combo,
    target: str,
    repeats: int,
    warmups: int,
    timeout: int,
    verbose: bool,
):
    project = _prepare_project(sample, combo, target)
    if project is None:
        reason = sample.uncovered or "样本源文件缺失。"
        return None, reason, True
    if target.startswith("linux-"):
        return _measure_linux_combo(
            sun, sample, combo, target, project, repeats, warmups, timeout, verbose
        )
    compile_values: list[float] = []
    compile_cpu_values: list[float] = []
    artifact: Path | None = None
    last_text = ""
    evidence: dict | None = None
    for _ in range(repeats):
        shutil.rmtree(project / "_build", ignore_errors=True)
        returncode, last_text, codes, elapsed, cpu_ms = _build(
            sun, combo, project, target, timeout
        )
        if cpu_ms > 0:
            compile_cpu_values.append(cpu_ms)
        if returncode != 0:
            blocked = codes and all(code in sample.allow_unavailable_codes for code in codes)
            if not compile_values and blocked:
                reason = "编译不可用（诊断码 " + "、".join(codes) + "）"
                return None, reason, True
            return None, "编译失败：" + _short(last_text), False
        artifact = _artifact(project, target, combo)
        if artifact is None:
            return None, "编译成功但未找到目标产物：" + str(project / "_build"), False
        if combo.compiler == "moonc":
            ok, reason, evidence = _moon_backend_evidence(project, combo)
            if not ok:
                return None, reason, False
        compile_values.append(elapsed)
    if artifact is None:
        return None, "没有可用产物。", False
    expected = _expected_for(sample, combo)
    for _ in range(warmups):
        try:
            warm = _run_once(artifact, target, timeout)
        except subprocess.TimeoutExpired:
            return None, f"预热运行超时（{timeout} 秒）", False
        if warm["退出码"] != 0:
            return None, "预热运行失败：退出码=" + str(warm["退出码"]), False
    run_values: list[float] = []
    run_cpu_values: list[float] = []
    peaks: list[int | None] = []
    for _ in range(repeats):
        try:
            outcome = _run_once(artifact, target, timeout)
        except subprocess.TimeoutExpired:
            return None, f"运行超时（{timeout} 秒）", False
        stdout = 测量.decode(outcome["标准输出"])
        stderr = 测量.decode(outcome["标准错误"]).strip()
        if outcome["退出码"] != 0:
            return None, f"运行退出码={outcome['退出码']} 标准错误={stderr[:200]!r}", False
        normalized = stdout.replace("\r\n", "\n")
        if normalized != expected:
            return None, f"输出不符：期望 {expected!r}，实际 {stdout!r}", False
        if stderr:
            return None, "标准错误非空：" + stderr[:200], False
        run_values.append(outcome["毫秒"])
        if outcome.get("CPU毫秒", 0.0) > 0:
            run_cpu_values.append(outcome["CPU毫秒"])
        peaks.append(outcome["峰值内存字节"])
        if verbose:
            print(
                f"    {sample.key}/{combo.key}/{target} 运行 "
                f"{outcome['毫秒']:.3f} 毫秒，峰值 {outcome['峰值内存字节']}"
            )
    peak = None
    known_peaks = [value for value in peaks if value]
    if known_peaks:
        peak = int(statistics.median(known_peaks))
    run_summary = 测量.summarize(run_values)
    compile_summary = 测量.summarize(compile_values)
    if compile_cpu_values:
        compile_summary["CPU中位毫秒"] = round(
            float(statistics.median(compile_cpu_values)), 3
        )
    if run_cpu_values:
        run_summary["CPU中位毫秒"] = round(
            float(statistics.median(run_cpu_values)), 3
        )
    throughput = sample.units / (run_summary["中位毫秒"] / 1000.0)
    metrics = {
        "编译": compile_summary,
        "产物字节": artifact.stat().st_size,
        "运行": run_summary,
        "峰值内存字节": peak,
        "吞吐次数每秒": round(throughput, 3),
        "单位": sample.unit,
        "每次执行单位数": sample.units,
    }
    if evidence is not None:
        metrics["后端验证"] = evidence
    if sample.key == "启动":
        metrics["启动退出毫秒"] = run_summary["中位毫秒"]
    if verbose:
        print(
            f"    {sample.key}/{combo.key}/{target} 编译 "
            f"{metrics['编译']['中位毫秒']:.3f} 毫秒，产物 {metrics['产物字节']} 字节"
        )
    return metrics, "", False


def _run_once(artifact: Path, target: str, timeout: int) -> dict:
    if target.startswith("linux-"):
        return 测量.run_wsl_measured(artifact, artifact.parent, timeout=timeout)
    return 测量.run_native(artifact, timeout=timeout)


def _short(text: str) -> str:
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    return lines[-1][:300] if lines else "无诊断输出"


def _collect(
    sun: Path,
    samples: list[Sample],
    targets: list[str],
    combos: list[Combo],
    repeats: int,
    warmups: int,
    timeout: int,
    verbose: bool,
    moon_capabilities: dict[tuple[str, str], tuple[bool, str]],
    concurrency: int,
):
    results: dict[str, dict[str, dict[str, dict]]] = {}
    unavailable: dict[str, dict[str, dict[str, str]]] = {}
    passed = failed = 0
    failures: list[str] = []
    cells: list[tuple[Sample, Combo, str, str, tuple[str, str] | None]] = []
    for sample in samples:
        results[sample.key] = {}
        unavailable[sample.key] = {}
        for target in targets:
            results[sample.key][target] = {}
            unavailable[sample.key][target] = {}
        for combo in combos:
            for target in targets:
                label = f"{sample.key}/{combo.key}/{TARGET_NAMES[target]}"
                pre: tuple[str, str] | None = None
                if combo.compiler == "moonc":
                    available, reason = moon_capabilities.get(
                        (target, combo.key),
                        (False, "未执行 MoonBit 官方编译器能力探测。"),
                    )
                    if not available:
                        pre = ("unavailable", reason)
                cells.append((sample, combo, target, label, pre))

    outcomes: dict[tuple[str, str, str], tuple[dict | None, str, bool]] = {}
    pending = [cell for cell in cells if cell[4] is None]
    if concurrency <= 1:
        for sample, combo, target, label, _ in pending:
            outcomes[(sample.key, combo.key, target)] = _measure_combo(
                sun, sample, combo, target, repeats, warmups, timeout, verbose
            )
    else:

        def run_cell(cell):
            sample, combo, target, label, _ = cell
            try:
                return _measure_combo(
                    sun, sample, combo, target, repeats, warmups, timeout, False
                )
            except Exception as exc:  # noqa: BLE001
                return None, f"测量任务异常：{exc}", False

        with ThreadPoolExecutor(max_workers=concurrency) as executor:
            future_map = {
                executor.submit(run_cell, cell): (cell[0].key, cell[1].key, cell[2])
                for cell in pending
            }
            for future in as_completed(future_map):
                outcomes[future_map[future]] = future.result()

    for sample, combo, target, label, pre in cells:
        if pre is not None:
            _, reason = pre
            unavailable[sample.key][target][combo.key] = reason
            print(f"[跳过] {label}：{reason}")
            continue
        metrics, reason, blocked = outcomes[(sample.key, combo.key, target)]
        if metrics is None:
            if blocked:
                unavailable[sample.key][target][combo.key] = reason
                print(f"[跳过] {label}：{reason}")
                continue
            failed += 1
            failures.append(label + "：" + reason)
            print(f"[失败] {label}：{reason}")
            continue
        results[sample.key][target][combo.key] = metrics
        passed += 1
        print(f"[完成] {label}")
    return results, unavailable, passed, failed, failures


def _baseline_document(
    environment_data: dict,
    results: dict,
    unavailable: dict,
    repeats: int,
    warmups: int,
    targets: list[str],
    combos: list[Combo],
    samples: list[Sample],
    mode: str = "严格",
    concurrency: int = 1,
) -> dict:
    sample_text: dict[str, dict] = {}
    for sample in samples:
        entry = {
            "说明": sample.purpose,
            "单位": sample.unit,
            "每次执行单位数": sample.units,
            "结果": results.get(sample.key, {}),
        }
        sample_text[sample.key] = entry
    return {
        "模式": "SunLot 编译器×语法形式×后端基准基线",
        "版本": SCHEMA_VERSION,
        "生成时间": environment_data["生成时间"],
        "组合": [combo_metadata(combo) for combo in COMBOS],
        "组合顺序": [combo.key for combo in COMBOS],
        "编译器说明": COMPILER_DOCS,
        "后端说明": BACKEND_NOTE,
        "语法形式说明": SURFACE_DOCS,
        "环境": environment_data,
        "指纹": 测量.fingerprint(environment_data),
        "运行配置": {
            "命令行": list(sys.argv),
            "配置档": PROFILE,
            "重复": repeats,
            "预热": warmups,
            "平台": targets,
            "测量模式": mode,
            "并发": concurrency,
            "编译器": [c for c in COMPILERS if any(x.compiler == c for x in combos)],
            "语法形式": [s for s in SURFACES if any(x.surface == s for x in combos)],
            "组合": [combo.key for combo in combos],
        },
        "阈值": THRESHOLDS,
        "阈值说明": THRESHOLD_TEXT,
        "噪声处理": "运行与编译分别记录墙钟时间与进程 CPU 时间；CPU 指标用于抵抗并发负载造成的墙钟膨胀。",
        "吞吐口径": "以进程总墙钟时间计算；Linux 为单次 WSL 驱动内测得的子进程墙钟。",
        "Linux测量口径": "Linux 构建、清理与运行在单次 WSL 调用内由驱动脚本逐子进程测量墙钟、ru_utime+ru_stime CPU 与 ru_maxrss，不含 wsl.exe 启动开销。",
        "输出校验": "比较前将标准输出的 Windows 换行 CRLF 统一为 LF。",
        "编译口径": "moonc 组合的编译墙钟覆盖 moon 及 C 编译器子进程；Windows 的编译 CPU 仅统计 moon 进程自身，Linux 经 GNU time 统计构建命令及其子进程；sun 组合统计 sun 进程。",
        "不可用指标": UNAVAILABLE_METRICS,
        "样本": sample_text,
        "不可用": unavailable,
    }


def _relative(value: float, baseline: float) -> float:
    if baseline == 0:
        return 0.0 if value == 0 else float("inf")
    return (value - baseline) / abs(baseline)


def _regressions(
    baseline: dict,
    current: dict,
    unavailable: dict,
    environment_data: dict,
    selected_keys: list[str],
    targets: list[str],
    combos: list[Combo],
) -> tuple[list[str], list[str]]:
    """只比较本次实际请求的组合，返回退化项与信息项。"""
    bad: list[str] = []
    notes: list[str] = []
    if baseline.get("版本") != SCHEMA_VERSION:
        return [
            f"基线版本 {baseline.get('版本')} 与当前 {SCHEMA_VERSION} 不一致；请用 --写入基线 重建。"
        ], notes
    if baseline.get("指纹") != 测量.fingerprint(environment_data):
        return [
            "基线环境指纹为 "
            + str(baseline.get("指纹"))
            + "，当前为 "
            + 测量.fingerprint(environment_data)
            + "；请在当前环境用 --写入基线 重建。"
        ], notes
    base_samples = baseline.get("样本", {})
    base_unavailable = baseline.get("不可用", {})
    for key in selected_keys:
        base_sample = base_samples.get(key, {})
        current_targets = current.get(key, {})
        base_results = base_sample.get("结果", {})
        if key not in base_samples:
            notes.append(key + "：基线缺少该样本，建议更新基线。")
            continue
        for combo in combos:
            for target in targets:
                label = f"{key}/{combo.key}/{TARGET_NAMES[target]}"
                base_metrics = base_results.get(target, {}).get(combo.key)
                current_metrics = current_targets.get(target, {}).get(combo.key)
                reason = unavailable.get(key, {}).get(target, {}).get(combo.key)
                if current_metrics is None:
                    if base_metrics is not None:
                        bad.append(
                            label + "：基线可测量，当前不可用"
                            + ("（" + reason + "）" if reason else "。")
                        )
                    continue
                if base_metrics is None:
                    notes.append(label + "：基线未记录结果，建议更新基线。")
                    continue
                for metric, threshold in THRESHOLDS.items():
                    base_value = _metric_value(base_metrics, metric)
                    current_value = _metric_value(current_metrics, metric)
                    if base_value is None or current_value is None:
                        continue
                    change = _relative(current_value, base_value)
                    limit = max(
                        threshold["绝对"], abs(base_value) * threshold["相对"]
                    )
                    if metric == "吞吐次数每秒":
                        regressed = (
                            current_value < base_value
                            and abs(current_value - base_value) > limit
                        )
                    else:
                        regressed = (
                            current_value > base_value
                            and abs(current_value - base_value) > limit
                        )
                    text = (
                        f"{label} {metric}：基线 {base_value:.3f}，"
                        f"当前 {current_value:.3f}，变化 {change:+.1%}"
                    )
                    if regressed:
                        bad.append(text + "，超出阈值（" + THRESHOLD_TEXT[metric] + "）。")
                    elif abs(change) > 0.25:
                        notes.append(text + "（阈值内）。")
    for key, key_targets in base_unavailable.items():
        if key not in selected_keys:
            continue
        for combo in combos:
            for target in targets:
                base_reason = key_targets.get(target, {}).get(combo.key)
                if base_reason is None:
                    continue
                if current.get(key, {}).get(target, {}).get(combo.key) is not None:
                    notes.append(
                        f"{key}/{combo.key}/{TARGET_NAMES[target]}："
                        "当前已可测量（基线记录为不可用：" + str(base_reason) + "）。"
                    )
    return bad, notes


def _metric_value(metrics: dict, metric: str):
    if metric == "编译毫秒":
        return (metrics.get("编译") or {}).get("中位毫秒")
    if metric == "编译CPU毫秒":
        return (metrics.get("编译") or {}).get("CPU中位毫秒")
    if metric == "运行毫秒":
        return (metrics.get("运行") or {}).get("中位毫秒")
    if metric == "运行CPU毫秒":
        return (metrics.get("运行") or {}).get("CPU中位毫秒")
    return metrics.get(metric)


def _print_table(results: dict) -> None:
    print(
        "\n样本       组合                    目标            编译中位ms  编译CPUms  "
        "产物KiB   运行中位ms  运行CPUms   峰值MiB   吞吐/秒"
    )
    for key, targets in results.items():
        for combo in COMBOS:
            for target in TARGETS:
                metrics = targets.get(target, {}).get(combo.key)
                if metrics is None:
                    continue
                combo_key = combo.key
                peak = metrics.get("峰值内存字节")
                peak_text = f"{peak / (1024 * 1024):.1f}" if peak else "不可用"
                print(
                    f"{key:<10} {combo_key:<23} {TARGET_NAMES[target]:<14} "
                    f"{metrics['编译']['中位毫秒']:>10.1f} "
                    f"{metrics['编译'].get('CPU中位毫秒', 0.0):>9.1f} "
                    f"{metrics['产物字节'] / 1024:>9.1f} "
                    f"{metrics['运行']['中位毫秒']:>11.1f} "
                    f"{metrics['运行'].get('CPU中位毫秒', 0.0):>9.1f} "
                    f"{peak_text:>9} "
                    f"{metrics['吞吐次数每秒']:>12.0f}"
                )


def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="SunLot 基准套件")
    parser.add_argument("--样本", nargs="+", help="选择样本")
    parser.add_argument(
        "--平台",
        nargs="+",
        choices=TARGETS,
        default=list(TARGETS),
        help="选择目标平台",
    )
    parser.add_argument(
        "--编译器",
        nargs="+",
        choices=COMPILERS,
        default=list(COMPILERS),
        help="选择编译器：moonc（MoonBit 官方）、sun（SunLot）",
    )
    parser.add_argument(
        "--语法",
        nargs="+",
        choices=SURFACES,
        default=list(SURFACES),
        help="选择语法形式：mbt（MoonBit 语法）、sun（中文语法）",
    )
    parser.add_argument(
        "--组合",
        nargs="+",
        metavar="组合键",
        help="按组合键选择：" + "、".join(COMBO_KEYS),
    )
    parser.add_argument(
        "--模式",
        choices=("严格", "验证"),
        default="严格",
        help="严格：串行测量用于基线与比较；验证：并发校验编译、运行与输出",
    )
    parser.add_argument(
        "--并发",
        default="auto",
        metavar="N",
        help="并发任务数：auto 或正整数；严格模式固定为 1",
    )
    parser.add_argument("--自检", action="store_true", help="运行基准模型自检")
    parser.add_argument("--重复", type=int, default=5, help="编译与运行重复次数")
    parser.add_argument("--预热", type=int, default=1, help="运行预热次数")
    parser.add_argument("--基线", default=str(DEFAULT_BASELINE), help="基线文件路径")
    parser.add_argument("--写入基线", action="store_true", help="写入或更新基线")
    parser.add_argument("--比较", action="store_true", help="与基线比较")
    parser.add_argument("--保留", action="store_true", help="保留工作目录")
    parser.add_argument("--详细", action="store_true", help="输出每次测量细节")
    parser.add_argument("--超时", type=int, default=300, help="单次构建或运行超时秒数")
    return parser.parse_args()


def main() -> int:
    args = _parse_args()
    if args.自检:
        completed = subprocess.run(
            [sys.executable, str(BENCH_ROOT / "自检.py")],
            cwd=str(REPO_ROOT),
        )
        return completed.returncode
    if args.重复 < 1:
        print("错误：--重复 至少为 1。", file=sys.stderr)
        return 2
    if args.预热 < 0:
        print("错误：--预热 不能为负。", file=sys.stderr)
        return 2
    try:
        concurrency = resolve_concurrency(
            args.并发, args.模式, os.cpu_count() or 1
        )
    except ValueError as exc:
        print("错误：" + str(exc), file=sys.stderr)
        return 2
    if args.模式 == "验证" and (args.写入基线 or args.比较):
        print(
            "错误：验证模式用于并发快速校验，不能用于基线写入或比较；请使用 --模式 严格。",
            file=sys.stderr,
        )
        return 2
    try:
        combos = select_combos(args.编译器, args.语法, args.组合)
    except ValueError as exc:
        print("错误：" + str(exc), file=sys.stderr)
        return 2
    selected = list(SAMPLES)
    if args.样本:
        wanted = set(args.样本)
        known = {sample.key for sample in SAMPLES}
        unknown = wanted - known
        if unknown:
            print("错误：未知样本：" + "、".join(sorted(unknown)), file=sys.stderr)
            return 2
        selected = [sample for sample in SAMPLES if sample.key in wanted]
    if "linux-x86_64" in args.平台 and not 测量.wsl_available():
        print("错误：环境缺少 wsl.exe，无法测量 Linux 目标。", file=sys.stderr)
        return 2
    sun = 测量.resolve_sun()
    environment_data = 测量.environment(sun)
    WORK_ROOT.mkdir(parents=True, exist_ok=True)
    compiler = _compiler_copy(sun)
    print("SunLot 基准")
    print("环境：" + environment_data["操作系统"] + "；" + environment_data["MoonBit"])
    print("构建标识：" + environment_data["构建标识"])
    print("编译器：" + "、".join(COMPILER_NAMES[c] for c in COMPILERS))
    print("语法形式：" + "、".join(SURFACE_NAMES[s] for s in SURFACES))
    print("组合顺序：" + " → ".join(combo.key for combo in combos))
    print("后端说明：" + BACKEND_NOTE)
    print(
        f"模式 {args.模式}，并发 {concurrency}，重复 {args.重复} 次，"
        f"预热 {args.预热} 次，配置档 {PROFILE}，平台 {'、'.join(args.平台)}"
    )
    moon_capabilities: dict[tuple[str, str], tuple[bool, str]] = {}
    for combo in combos:
        if combo.compiler != "moonc":
            continue
        for target in args.平台:
            available, reason = _moon_probe(combo, target, args.超时)
            moon_capabilities[(target, combo.key)] = (available, reason)
            if available:
                print(f"[能力] {combo.key}/{target}：可用")
            else:
                print(f"[能力] {combo.key}/{target}：不可用（{reason}）")
    results, unavailable, passed, failed, failures = _collect(
        compiler,
        selected,
        args.平台,
        combos,
        args.重复,
        args.预热,
        args.超时,
        args.详细,
        moon_capabilities,
        concurrency,
    )
    _print_table(results)
    baseline_path = Path(args.基线)
    if not baseline_path.is_absolute():
        baseline_path = Path.cwd() / baseline_path
    if args.写入基线 and failed:
        print("\n错误：存在失败项，未写入基线。", file=sys.stderr)
        failed += 1
    elif args.写入基线:
        document = _baseline_document(
            environment_data,
            results,
            unavailable,
            args.重复,
            args.预热,
            args.平台,
            combos,
            selected,
            args.模式,
            concurrency,
        )
        测量.write_json(baseline_path, document)
        print("\n[通过] 基线写入：" + str(baseline_path))
        passed += 1
    elif args.比较:
        if not baseline_path.is_file():
            print("\n错误：基线文件不存在：" + str(baseline_path), file=sys.stderr)
            failed += 1
        else:
            baseline = 测量.load_json(baseline_path)
            bad, notes = _regressions(
                baseline,
                results,
                unavailable,
                environment_data,
                [sample.key for sample in selected],
                args.平台,
                combos,
            )
            if bad:
                failed += 1
                print("\n[失败] 基线比较：")
                for item in bad:
                    print("  - " + item)
                failures.extend(bad)
            else:
                passed += 1
                print("\n[通过] 基线比较：全部指标在阈值内")
            for item in notes:
                print("  [说明] " + item)
    if not args.比较 and baseline_path.is_file() and not args.写入基线:
        print("\n基线已存在：" + str(baseline_path) + "；使用 --比较 启动比较。")
    if not args.保留:
        shutil.rmtree(WORK_ROOT, ignore_errors=True)
    else:
        print("\n工作目录保留：" + str(WORK_ROOT))
    print(f"\n共 {passed + failed} 项，通过 {passed}，失败 {failed}")
    emit_result("基准", passed, failed)
    skipped = sum(
        len(combos_by_target)
        for targets in unavailable.values()
        for combos_by_target in targets.values()
    )
    if skipped:
        print(f"跳过 {skipped} 项（不可用原因见上方）。")
    if failures:
        print("失败清单：")
        for item in failures:
            print("  - " + item)
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
