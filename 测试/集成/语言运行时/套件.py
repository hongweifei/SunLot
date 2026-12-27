#!/usr/bin/env python3
"""语言运行时协议测试（Windows 本机与 Linux WSL，裸机结构校验）。

覆盖错误通道代码/说明、固定名称编译期常量约束与模块初始化禁用构造、
设置退出码与写出错误、调试/发布断言差异、除零/最小数/移位/下标越界
运行错误协议（R 代号、标准错误、退出码 2）以及调用栈溢出资源错误。
测试样例位于 `测试/集成/语言运行时/用例/`，经 `sun build` 生成产物后运行。
"""

from __future__ import annotations

import sys
from functools import partial
from pathlib import Path

from 辅助 import (  # noqa: E402
    Reporter,
    并发执行,
    WorkDir,
    build_project,
    decode,
    detail_of,
    diagnostic_codes,
    make_project,
    repo_root,
    resolve_sun,
    run_cmd,
    run_wsl,
    selected_targets,
    wsl_available,
)

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "用例"

# 测试样例、期望标准输出、期望退出码、期望标准错误包含片段、是否编译失败、仅调试
CASES = [
    ("错误字段", "错误字段.sun", "E-DIV\n：\n除数不能为零\n继续\n", 0, "", False, False),
    ("常量有效", "常量有效.sun", "14\n常量\n", 0, "", False, False),
    ("常量分配", "常量分配.sun", "", 1, "固定名称初值不能分配表", True, False),
    ("模块初始化离开时", "模块初始化离开时.sun", "", 1, "模块初始化不得使用「离开时」等清理语句", True, False),
    ("模块初始化报错", "模块初始化报错.sun", "", 1, "模块初始化不得使用「报错」", True, False),
    (
        "退出码覆盖运行错误",
        "退出码覆盖运行错误.sun",
        "",
        2,
        "运行错误[R2001]",
        False,
        False,
    ),
    ("常量循环", "常量循环.sun", "", 1, "循环引用", True, False),
    ("常量不纯", "常量不纯.sun", "", 1, "不能调用函数", True, False),
    ("模块初始化禁止", "模块初始化禁止.sun", "", 1, "模块初始化不得使用「返回」", True, False),
    (
        "模块初始化未处理错误",
        "模块初始化未处理错误.sun",
        "",
        1,
        "模块初始化不得传播未处理的错误",
        True,
        False,
    ),
    ("模块初始化允许捕获", "模块初始化允许捕获.sun", "启动失败\n入口\n", 0, "", False, False),
    ("设置退出码", "设置退出码.sun", "设置后继续\n", 9, "", False, False),
    (
        "写出错误",
        "写出错误.sun",
        "标准输出\n",
        0,
        "标准错误第一行\n标准错误第二行\n",
        False,
        False,
    ),
    ("断言调试", "断言调试.sun", "断言前\n", 2, "运行错误[R4001]", False, False),
    ("除零", "除零.sun", "", 2, "运行错误[R2001]", False, False),
    ("下标越界", "下标越界.sun", "", 2, "运行错误[R3001]", False, False),
    ("资源调用栈", "资源调用栈.sun", "", 3, "运行错误[R9001]", False, False),
    ("退出码越界", "退出码越界.sun", "", 2, "运行错误[R2001]", False, False),
    ("取余除零", "取余除零.sun", "", 2, "运行错误[R2001]", False, False),
    ("最小数除负一", "最小数除负一.sun", "", 2, "运行错误[R2001]", False, False),
    ("最小数取余负一", "最小数取余负一.sun", "", 2, "运行错误[R2001]", False, False),
    ("移位越界", "移位越界.sun", "", 2, "运行错误[R2001]", False, False),
    ("定长表越界", "定长表越界.mbt", "", 2, "运行错误[R3001]", False, False),
    ("负下标", "负下标.mbt", "", 2, "运行错误[R3001]", False, False),
    (
        "词法无匹配",
        "词法无匹配.mbt",
        "",
        2,
        "运行错误[R2001]（main.mbt：第 3 行第 16 列）：词法扫描无匹配分支。",
        False,
        False,
    ),
    (
        "错误嵌套传播",
        "错误嵌套传播.sun",
        "外层处理\nE-IN\n：\n内层说明\n",
        0,
        "",
        False,
        False,
    ),
    ("报错实参个数", "报错实参个数.sun", "", 1, "报错需要 1 个或 2 个文本参数", True, False),
    (
        "清理传播",
        "清理传播.sun",
        "清理内\n清理外\nE-CLEAN\n：\n清理路径\n完成\n",
        0,
        "",
        False,
        False,
    ),
]

RELEASE_CASES = [
    ("断言发布", "断言调试.sun", "断言前\n断言后\n", 0, ""),
]

BARE_METAL_CASES = ["设置退出码", "写出错误", "常量有效", "取余除零"]


def _run_protocol_case(
    reporter,
    *,
    sun: Path,
    work: Path,
    index: int,
    name: str,
    fixture: str,
    expected_stdout: str,
    expected_exit: int,
    expected_stderr: str,
    expect_compile_error: bool,
    target: str,
    use_wsl: bool,
) -> None:
    source = FIXTURES / fixture
    project = make_project(
        work / f"{index}_{target.split('-')[0]}", source, package_name="语言运行时用例"
    )
    compiled, artifacts = build_project(sun, project, target)
    if expect_compile_error:
        ok = compiled.returncode != 0 and has_fragment(
            compiled, expected_stderr
        )
        reporter.check(
            ok,
            f"{name} {target} 编译诊断",
            f"期望编译失败且诊断包含“{expected_stderr}”；实际 {detail_of(compiled)}",
        )
        if ok:
            codes = diagnostic_codes(compiled)
            reporter.check(
                len(codes) > 0,
                f"{name} {target} 诊断代码",
                f"期望至少一个诊断代码；实际 {detail_of(compiled)}",
            )
        return
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(
            f"{name} {target} 编译",
            f"期望生成产物；实际 {detail_of(compiled)} 产物数={len(artifacts)}",
        )
        return
    reporter.ok(f"{name} {target} 编译")
    ran = run_artifact(artifacts[0], use_wsl)
    if ran is None:
        reporter.fail(f"{name} {target} 运行", "环境缺少 wsl.exe")
        return
    stdout = decode(ran.stdout)
    stderr = decode(ran.stderr)
    ok = (
        ran.returncode == expected_exit
        and stdout == expected_stdout
        and expected_stderr in stderr
    )
    reporter.check(
        ok,
        f"{name} {target} 运行",
        (
            f"期望退出码={expected_exit} 标准输出={expected_stdout!r} "
            f"且标准错误包含={expected_stderr!r}；"
            f"实际退出码={ran.returncode} 标准输出={stdout!r} 标准错误={stderr!r}"
        ),
    )


def _run_release_case(
    reporter,
    *,
    sun: Path,
    work: Path,
    index: int,
    name: str,
    fixture: str,
    expected_stdout: str,
    expected_exit: int,
    expected_stderr: str,
    target: str,
    use_wsl: bool,
) -> None:
    source = FIXTURES / fixture
    project = make_project(
        work / f"release_{index}_{target.split('-')[0]}",
        source,
        package_name="语言运行时发布用例",
    )
    compiled, artifacts = build_project(sun, project, target, profile="release")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(
            f"{name} {target} 编译",
            f"期望生成产物；实际 {detail_of(compiled)} 产物数={len(artifacts)}",
        )
        return
    ran = run_artifact(artifacts[0], use_wsl)
    if ran is None:
        reporter.fail(f"{name} {target} 运行", "环境缺少 wsl.exe")
        return
    stdout = decode(ran.stdout)
    stderr = decode(ran.stderr)
    reporter.check(
        stdout == expected_stdout
        and expected_stderr in stderr
        and ran.returncode == expected_exit,
        f"{name} {target} 运行",
        (
            f"期望退出码={expected_exit} 标准输出={expected_stdout!r}；"
            f"实际退出码={ran.returncode} 标准输出={stdout!r} 标准错误={stderr!r}"
        ),
    )


def _run_bare_metal_case(
    reporter,
    *,
    sun: Path,
    work: Path,
    index: int,
    fixture: str,
) -> None:
    source = FIXTURES / (fixture + ".sun")
    project = make_project(
        work / f"bare_{index}", source, package_name="语言运行时裸机用例"
    )
    compiled, artifacts = build_project(sun, project, "bare-metal-x86_64")
    reporter.check(
        compiled.returncode == 0 and len(artifacts) > 0,
        f"{fixture} 裸机编译",
        f"期望生成裸机产物；实际 {detail_of(compiled)} 产物数={len(artifacts)}",
    )


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("语言运行时协议")
    with WorkDir("language-runtime") as work:
        targets = selected_targets(
            (("windows-x86_64", False), ("linux-x86_64", True))
        )
        tasks = [
            partial(
                _run_protocol_case,
                sun=sun,
                work=work,
                index=index,
                name=name,
                fixture=fixture,
                expected_stdout=expected_stdout,
                expected_exit=expected_exit,
                expected_stderr=expected_stderr,
                expect_compile_error=expect_compile_error,
                target=target,
                use_wsl=use_wsl,
            )
            for index, (
                name,
                fixture,
                expected_stdout,
                expected_exit,
                expected_stderr,
                expect_compile_error,
                _debug_only,
            ) in enumerate(CASES)
            for target, use_wsl in targets
        ]
        tasks.extend(
            partial(
                _run_release_case,
                sun=sun,
                work=work,
                index=index,
                name=name,
                fixture=fixture,
                expected_stdout=expected_stdout,
                expected_exit=expected_exit,
                expected_stderr=expected_stderr,
                target=target,
                use_wsl=use_wsl,
            )
            for index, (
                name,
                fixture,
                expected_stdout,
                expected_exit,
                expected_stderr,
            ) in enumerate(RELEASE_CASES)
            for target, use_wsl in targets
        )
        tasks.extend(
            partial(
                _run_bare_metal_case,
                sun=sun,
                work=work,
                index=index,
                fixture=fixture,
            )
            for index, fixture in enumerate(BARE_METAL_CASES)
        )
        并发执行(reporter, tasks)
    return reporter.finish()


def has_fragment(completed, fragment: str) -> bool:
    return fragment in decode(completed.stdout + completed.stderr)


def run_artifact(exe: Path, use_wsl: bool):
    if use_wsl:
        if not wsl_available():
            return None
        return run_wsl(exe, timeout=120)
    return run_cmd([exe], timeout=120)


if __name__ == "__main__":
    raise SystemExit(main())
