"""驱动端到端套件聚合。"""

from __future__ import annotations

from functools import partial
from pathlib import Path

from 辅助 import Reporter, WorkDir, 并发执行, decode, resolve_sun, run_cmd

from .基础用例 import (
    ILLEGAL,
    LEGAL,
    run_illegal_case,
    run_legal_case,
    test_mbt_exit_package,
    test_mixed_package,
)
from .工程管理套件 import TASKS as PROJECT_MANAGEMENT_TASKS
from .IR转储 import test_ir_dump
from .测试声明 import test_manifest
from .单二进制 import test_single_binary_flow
from .裸机 import BARE_METAL_TARGETS, run_bare_metal_target


def _run(reporter: Reporter, sun: Path, work: Path, target: str | None = None) -> None:
    """运行驱动端到端套件。"""
    version = run_cmd([sun, "version"])
    first_line = decode(version.stdout).splitlines()
    print("sun 版本：" + (first_line[0].strip() if first_line else "<无输出>"))
    tasks = [
        partial(
            run_legal_case,
            sun=sun,
            work=work,
            case_id=case_id,
            lang=lang,
            source=source,
            expected_stdout=expected_stdout,
            expected_exit=expected_exit,
        )
        for case_id, lang, source, expected_stdout, expected_exit in LEGAL
    ]
    tasks.append(partial(test_mixed_package, sun=sun, work=work))
    tasks.append(partial(test_mbt_exit_package, sun=sun, work=work))
    tasks.extend(
        partial(
            run_bare_metal_target,
            sun=sun,
            work=work,
            target=target_name,
            is_aarch64=is_aarch64,
            qemu_name=qemu_name,
            expected_qemu_exit=expected_qemu_exit,
        )
        for target_name, is_aarch64, qemu_name, expected_qemu_exit
        in BARE_METAL_TARGETS
    )
    tasks.append(partial(test_single_binary_flow, sun=sun, work=work))
    tasks.extend(
        partial(
            run_illegal_case,
            sun=sun,
            work=work,
            case_id=case_id,
            lang=lang,
            path=path,
            expected=expected,
        )
        for case_id, lang, path, expected in ILLEGAL
    )
    tasks.append(partial(test_manifest, sun=sun, work=work))
    tasks.append(partial(test_ir_dump, sun=sun, work=work))
    tasks.extend(
        partial(task, sun=sun, work=work) for task in PROJECT_MANAGEMENT_TASKS
    )
    并发执行(reporter, tasks)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("驱动端到端")
    with WorkDir("driver") as work:
        _run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
