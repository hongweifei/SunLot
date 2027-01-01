#!/usr/bin/env python3
"""生态接口与源码依赖集成套件。

覆盖真实 `.mbti` 参数/默认/方法元数据、传递源码依赖发现、
重复与循环依赖、仅接口包与无接口源码包，以及核心源码包覆盖。
"""

from __future__ import annotations

import shutil
from functools import partial
from pathlib import Path

from 辅助 import (
    Reporter,
    并发执行,
    WorkDir,
    build_project,
    install_vendored_packages,
    decode,
    detail_of,
    parse_diagnostics,
    resolve_sun,
    run_cmd,
)

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "用例"

RUN_CASES = [
    ("接口元数据与默认值", "接口元数据/defaults", "7\n9\n5\n8\n7\n"),
    ("传递源码依赖", "传递源码依赖", "base-init\nquiet-init\n8\n"),
    ("重复依赖去重", "重复依赖", "b-init\n1\n2\n"),
    ("无接口源码包", "无接口源码包", "21\n"),
    ("空接口源码包", "空接口源码包", "21\n"),
    ("核心源码包覆盖", "核心源码", "2147483647\n5\n9\n"),
    ("本地子包mbt到mbt", "本地子包mbt到mbt", "12\n"),
    ("本地子包mbt到sun", "本地子包mbt到sun", "12\n"),
    ("本地子包sun到mbt", "本地子包sun到mbt", "12\n"),
    ("本地子包sun到sun", "本地子包sun到sun", "12\n"),
    ("本地子包值默认", "本地子包值默认", "util-init\n41\n7\n9\n"),
    ("接口元信息闭包", "接口元信息闭包", "4\n"),
    ("外部sun包", "外部sun包", "7\n"),
    ("外部sun经mbt消费", "外部sun经mbt消费", "11\n"),
    ("外部mbt被sun消费", "外部mbt被sun消费", "4\n"),
    ("再导出枚举构造子", "再导出枚举构造子", "3\n"),
    ("源码依赖字段访问", "源码依赖字段访问", "19\n"),
]


def _copy_fixture(work: Path, label: str, fixture: str) -> Path:
    project = work / label
    if project.exists():
        shutil.rmtree(project)
    shutil.copytree(FIXTURES / fixture, project)
    vendored = project / "third_party"
    if vendored.is_dir():
        install_vendored_packages(project, vendored)
        shutil.rmtree(vendored)
    return project


def _build_and_run(
    reporter: Reporter,
    sun: Path,
    work: Path,
    label: str,
    fixture: str,
    expected: str,
) -> None:
    project = _copy_fixture(work, label, fixture)
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(f"{label} 构建", f"期望生成产物；实际 {detail_of(compiled)}")
        return
    reporter.ok(f"{label} 构建")
    ran = run_cmd([artifacts[0]], timeout=60)
    output = decode(ran.stdout)
    reporter.check(
        ran.returncode == 0 and output == expected,
        f"{label} 运行",
        f"期望输出={expected!r} 退出码=0；实际输出={output!r} 退出码={ran.returncode}",
    )


def _cycle_is_deterministic(reporter: Reporter, sun: Path, work: Path) -> None:
    project = _copy_fixture(work, "循环依赖", "循环依赖")
    first = run_cmd(
        [sun, "build", "--backend", "原生", "--target", "windows-x86_64"],
        cwd=project,
        timeout=2400,
    )
    first_diags = parse_diagnostics(first)
    first_messages = [str(item.get("code", "")) + ":" + str(item.get("message", "")) for item in first_diags]
    if project.exists():
        shutil.rmtree(project)
    project = _copy_fixture(work, "循环依赖", "循环依赖")
    second = run_cmd(
        [sun, "build", "--backend", "原生", "--target", "windows-x86_64"],
        cwd=project,
        timeout=2400,
    )
    second_diags = parse_diagnostics(second)
    second_messages = [str(item.get("code", "")) + ":" + str(item.get("message", "")) for item in second_diags]
    has_cycle = any(
        item.get("code") == "SE3002" for item in first_diags
    )
    reporter.check(
        first.returncode != 0
        and first.returncode == second.returncode
        and has_cycle
        and first_messages == second_messages
        and any("moonbitlang/itest/a" in text and "moonbitlang/itest/b" in text for text in first_messages),
        "循环依赖确定性诊断",
        f"首次={detail_of(first)}；二次={detail_of(second)}",
    )


def _interface_only_cases(reporter: Reporter, sun: Path, work: Path) -> None:
    project = _copy_fixture(work, "仅接口包", "仅接口包")
    checked = run_cmd(
        [
            sun,
            "check",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
        ],
        cwd=project,
        timeout=2400,
    )
    reporter.check(
        checked.returncode == 0,
        "仅接口包语义检查通过",
        f"实际 {detail_of(checked)}",
    )
    built = run_cmd(
        [
            sun,
            "build",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
        ],
        cwd=project,
        timeout=2400,
    )
    diags = parse_diagnostics(built)
    reporter.check(
        built.returncode != 0
        and any(
            item.get("code") == "SF1000"
            and "仅提供接口摘要" in str(item.get("message", ""))
            and "moonbitlang/itest/only" in str(item.get("message", ""))
            for item in diags
        ),
        "仅接口包给出精确缺少源码诊断",
        f"实际 {detail_of(built)}",
    )

    omitted = _copy_fixture(work, "仅接口包省略默认值", "仅接口包省略默认值")
    omitted_build = run_cmd(
        [
            sun,
            "build",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
        ],
        cwd=omitted,
        timeout=2400,
    )
    omitted_diags = parse_diagnostics(omitted_build)
    reporter.check(
        omitted_build.returncode != 0
        and any(
            item.get("code") == "SF1000"
            and "仅提供接口摘要" in str(item.get("message", ""))
            and "moonbitlang/itest/only" in str(item.get("message", ""))
            for item in omitted_diags
        ),
        "接口摘要可选参数省略时给出精确缺少源码诊断",
        f"实际 {detail_of(omitted_build)}",
    )


def run(reporter: Reporter, sun: Path, work: Path) -> None:
    tasks = [
        partial(
            _build_and_run,
            sun=sun,
            work=work,
            label=label,
            fixture=fixture,
            expected=expected,
        )
        for label, fixture, expected in RUN_CASES
    ]
    tasks.append(partial(_cycle_is_deterministic, sun=sun, work=work))
    tasks.append(partial(_interface_only_cases, sun=sun, work=work))
    并发执行(reporter, tasks)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("生态接口与源码依赖")
    with WorkDir("ecoiface") as work:
        run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
