"""测试进程执行与诊断解析。"""

from __future__ import annotations

import json
import os
import shlex
import shutil
import subprocess
from pathlib import Path

from .环境 import wsl_path


def decode(data: bytes) -> str:
    return data.decode("utf-8", "replace")


def run_cmd(
    args,
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    timeout: int = 180,
) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(a) for a in args],
        cwd=str(cwd) if cwd else None,
        env={**os.environ, **(env or {})},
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


def wsl_available() -> bool:
    return shutil.which("wsl.exe") is not None or shutil.which("wsl") is not None


def run_wsl(
    program: Path,
    *,
    args=(),
    cwd: Path | None = None,
    timeout: int = 120,
) -> subprocess.CompletedProcess:
    """在 WSL 中执行 Linux 产物并返回其退出码与输出。"""
    wsl = shutil.which("wsl.exe") or shutil.which("wsl")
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
    return subprocess.run(
        [wsl, "-e", "bash", "-lc", command],
        capture_output=True,
        timeout=timeout,
    )
