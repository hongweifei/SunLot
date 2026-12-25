"""驱动端到端测试的专用辅助：断言与检查命令封装。"""

from __future__ import annotations

from pathlib import Path
from typing import Any

from 辅助 import run_cmd


def is_subsequence_lines(original: str, updated: str) -> bool:
    """原始非空行是否按原相对顺序保留在更新文本中。"""
    remaining = [line for line in updated.splitlines() if line.strip()]
    start = 0
    for line in original.splitlines():
        if not line.strip():
            continue
        found = False
        for index in range(start, len(remaining)):
            if remaining[index] == line:
                start = index + 1
                found = True
                break
        if not found:
            return False
    return True


def pick(mapping: dict[str, Any], *keys: str) -> Any:
    for key in keys:
        if key in mapping:
            return mapping[key]
    return None


def base_check(
    sun: Path,
    cwd: Path,
    *extra: str,
    profile: str = "debug",
):
    return run_cmd(
        [
            sun,
            "check",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            profile,
            *extra,
        ],
        cwd=cwd,
    )
