"""测试进程执行与诊断解析。"""

from __future__ import annotations

import json
import os
import shlex
import shutil
import subprocess
from pathlib import Path


def decode(data: bytes) -> str:
    return data.decode("utf-8", "replace")


def run_cmd(
    args,
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    env_unset: set[str] | None = None,
    timeout: int = 180,
) -> subprocess.CompletedProcess:
    child_env = {**os.environ, **(env or {})}
    for key in env_unset or ():
        child_env.pop(key, None)
    return subprocess.run(
        [str(a) for a in args],
        cwd=str(cwd) if cwd else None,
        env=child_env,
        capture_output=True,
        timeout=timeout,
    )


def parse_diagnostics(completed: subprocess.CompletedProcess) -> list[dict]:
    """解析 sun 标准错误或标准输出中的 JSON 诊断行。"""
    text = decode(completed.stderr).strip()
    if not text:
        text = decode(completed.stdout).strip()
    diagnostics: list[dict] = []
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith(("{", "[")):
            continue
        try:
            value = json.loads(line)
        except json.JSONDecodeError:
            continue
        if isinstance(value, list):
            diagnostics.extend(dict(item) for item in value if isinstance(item, dict))
        elif isinstance(value, dict):
            diagnostics.append(value)
    return diagnostics


def detail_of(
    completed: subprocess.CompletedProcess,
    *,
    max_diagnostics: int = 2,
    max_output: int = 300,
) -> str:
    """把命令结果格式化为统一的失败详情：退出码、诊断摘要与截断输出。"""
    diagnostics = parse_diagnostics(completed)
    text = decode(completed.stderr + completed.stdout).strip()
    return (
        f"退出码={completed.returncode} 诊断={diagnostics[:max_diagnostics]} "
        f"输出={text[:max_output]!r}"
    )


def diagnostic_codes(completed: subprocess.CompletedProcess) -> list[str]:
    return [str(item.get("code", "")) for item in parse_diagnostics(completed)]


def has_error_diagnostic(completed: subprocess.CompletedProcess) -> bool:
    for item in parse_diagnostics(completed):
        if item.get("severity") == "error":
            return True
    return False


def wsl_path(path: Path) -> str:
    resolved = Path(path).resolve()
    drive = resolved.drive.rstrip(":")
    if not drive:
        raise RuntimeError(f"错误：无法把路径转换为 WSL 路径：{resolved}")
    parts = resolved.parts[1:]
    return "/mnt/" + drive.lower() + "/" + "/".join(parts)


def wsl_executable() -> str | None:
    return shutil.which("wsl.exe") or shutil.which("wsl")


def wsl_available() -> bool:
    return wsl_executable() is not None


def wsl_shell(command: str, *, timeout: int = 120) -> subprocess.CompletedProcess:
    """经 WSL 的 bash 登录外壳执行命令。"""
    wsl = wsl_executable()
    if not wsl:
        raise RuntimeError("错误：未找到 wsl.exe，无法执行 WSL 命令。")
    return run_cmd([wsl, "-e", "bash", "-lc", command], timeout=timeout)


def wsl_command_exists(name: str) -> bool:
    """检查 WSL 内是否存在指定命令。"""
    wsl = wsl_executable()
    if not wsl:
        return False
    return (
        run_cmd([wsl, "-e", "bash", "-lc", "command -v " + shlex.quote(name)])
        .returncode
        == 0
    )


def wsl_readelf(args: str, path: Path) -> subprocess.CompletedProcess:
    """在 WSL 内对指定产物运行 readelf。"""
    return wsl_shell("readelf " + args + " " + shlex.quote(wsl_path(path)))


def run_wsl(
    program: Path,
    *,
    args=(),
    cwd: Path | None = None,
    timeout: int = 120,
) -> subprocess.CompletedProcess:
    """在 WSL 中执行 Linux 产物并返回其退出码与输出。"""
    wsl = wsl_executable()
    if not wsl:
        raise RuntimeError("错误：未找到 wsl.exe，无法运行 Linux 目标产物。")
    workdir = cwd if cwd is not None else program.parent
    command = (
        "cd " + shlex.quote(wsl_path(workdir))
        + " && chmod +x " + shlex.quote(wsl_path(program))
        + " && " + shlex.quote(wsl_path(program))
    )
    for arg in args:
        command += " " + shlex.quote(str(arg))
    return wsl_shell(command, timeout=timeout)
