"""驱动端到端套件聚合。"""

from __future__ import annotations

from pathlib import Path

from 辅助 import Reporter, WorkDir, decode, resolve_sun, run_cmd

from .基础用例 import (
    LEGAL,
    check_case,
    compile_and_run_case,
    test_illegal_cases,
    test_mbt_exit_package,
    test_mixed_package,
)
from .工程管理套件 import run as run_project_management
from .IR转储 import test_ir_dump
from .测试声明 import test_manifest
from .单二进制 import test_single_binary_flow
from .裸机 import test_bare_metal


def _run(reporter: Reporter, sun: Path, work: Path, target: str | None = None) -> None:
    """运行驱动端到端套件。"""
    version = run_cmd([sun, "version"])
    first_line = decode(version.stdout).splitlines()
    print("sun 版本：" + (first_line[0].strip() if first_line else "<无输出>"))
    for case_name, lang, source, stdout, exit_code in LEGAL:
        check_case(reporter, sun, case_name, lang, source)
        compile_and_run_case(
            reporter, sun, work, case_name, lang, source, stdout, exit_code
        )
    test_mixed_package(reporter, sun, work)
    test_mbt_exit_package(reporter, sun, work)
    test_bare_metal(reporter, sun, work)
    test_single_binary_flow(reporter, sun, work)
    test_illegal_cases(reporter, sun, work)
    test_manifest(reporter, sun, work)
    test_ir_dump(reporter, sun, work)
    run_project_management(reporter, sun, work)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("驱动端到端")
    with WorkDir("driver") as work:
        _run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
