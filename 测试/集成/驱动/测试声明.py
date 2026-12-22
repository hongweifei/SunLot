"""测试声明清单与运行。"""

from __future__ import annotations

import shutil
from pathlib import Path

from 辅助 import Reporter, decode, parse_diagnostics, run_cmd

FIXTURES = Path(__file__).resolve().parent / "用例"


def test_manifest(reporter: Reporter, sun: Path, work: Path) -> None:
    """使用一体化 `sun test` 运行含测试声明的工程。"""
    pkg = work / "测试声明"
    if pkg.exists():
        shutil.rmtree(pkg)
    shutil.copytree(FIXTURES / "测试声明", pkg)
    completed = run_cmd(
        [
            sun,
            "test",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
        ],
        cwd=pkg,
    )
    diags = parse_diagnostics(completed)
    reporter.check(
        completed.returncode == 0 and not any(d.get("severity") == "error" for d in diags),
        "sun test 测试声明运行",
        (
            f"期望退出码 0 且无错误诊断；实际退出码={completed.returncode} "
            f"诊断={diags[:1]} 输出={decode(completed.stdout + completed.stderr)[:300]!r}"
        ),
    )
