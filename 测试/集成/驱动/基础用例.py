"""驱动端到端测试的语言行为用例。"""

from __future__ import annotations

import shutil
from pathlib import Path

from 辅助 import (
    Reporter,
    build_project,
    decode,
    diagnostic_codes,
    make_project,
    parse_diagnostics,
    run_cmd,
    run_wsl,
    selected_targets,
    wsl_available,
)

FIXTURES = Path(__file__).resolve().parent / "用例"

LEGAL = [
    ("字符串输出", "sun", FIXTURES / "字符串输出" / "主程序.sun", "你好，世界！\n", 0),
    ("字符串输出", "mbt", FIXTURES / "字符串输出" / "主程序.mbt", "你好，世界！\n", 0),
    ("函数调用", "sun", FIXTURES / "函数调用" / "主程序.sun", "42\n", 0),
    ("函数调用", "mbt", FIXTURES / "函数调用" / "主程序.mbt", "42\n", 0),
    ("记录字段", "sun", FIXTURES / "记录字段" / "主程序.sun", "张三\n18\n", 0),
    ("记录字段", "mbt", FIXTURES / "记录字段" / "主程序.mbt", "张三\n18\n", 0),
    ("枚举载荷", "sun", FIXTURES / "枚举载荷" / "主程序.sun", "圆形\n3\n", 0),
    ("枚举载荷", "mbt", FIXTURES / "枚举载荷" / "主程序.mbt", "圆形\n3\n", 0),
    ("条件控制", "sun", FIXTURES / "条件控制" / "主程序.sun", "正确\n", 0),
    ("条件控制", "mbt", FIXTURES / "条件控制" / "主程序.mbt", "正确\n", 0),
    ("句式调用", "sun", FIXTURES / "句式调用" / "主程序.sun", "12\n", 0),
    ("句式调用", "mbt", FIXTURES / "句式调用" / "主程序.mbt", "12\n", 0),
    ("错误捕获", "sun", FIXTURES / "错误捕获" / "主程序.sun", "除数为零\n", 0),
    ("错误捕获", "mbt", FIXTURES / "错误捕获" / "主程序.mbt", "除数为零\n", 0),
    ("退出码", "sun", FIXTURES / "退出码" / "主程序.sun", "退出测试\n", 7),
    ("文本插值", "sun", FIXTURES / "文本插值" / "主程序.sun", "合计为42。\n", 0),
    ("文本插值", "mbt", FIXTURES / "文本插值" / "主程序.mbt", "合计为42。\n", 0),
    (
        "浮点比较",
        "sun",
        FIXTURES / "浮点比较" / "主程序.sun",
        "3.5\ntrue\nfalse\ntrue\ntrue\nfalse\ntrue\ntrue\nfalse\nfalse\ntrue\ntrue\nfalse\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\ntrue\ntrue\ntrue\nfalse\ntrue\ntrue\n",
        0,
    ),
    (
        "浮点比较",
        "mbt",
        FIXTURES / "浮点比较" / "主程序.mbt",
        "3.5\ntrue\nfalse\ntrue\ntrue\ntrue\ntrue\nfalse\ntrue\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\ntrue\nfalse\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\ntrue\ntrue\ntrue\nfalse\ntrue\ntrue\n",
        0,
    )
]

ILLEGAL = [
    ("类型不匹配", "sun", FIXTURES / "非法输入" / "类型不匹配.sun", "SE2001"),
    ("类型不匹配", "mbt", FIXTURES / "非法输入" / "类型不匹配.mbt", "SE2001"),
    ("未定义名称", "sun", FIXTURES / "非法输入" / "未定义名称.sun", "SE1001"),
    ("未定义名称", "mbt", FIXTURES / "非法输入" / "未定义名称.mbt", "SE1001"),
    ("缺少句号", "sun", FIXTURES / "非法输入" / "缺少句号.sun", "SL2001"),
    ("分支未收束", "sun", FIXTURES / "非法输入" / "分支未收束.sun", "SL2001"),
    ("实参数量", "sun", FIXTURES / "非法输入" / "实参数量.sun", "SE2003"),
    ("实参数量", "mbt", FIXTURES / "非法输入" / "实参数量.mbt", "SE2003"),
    ("返回类型", "sun", FIXTURES / "非法输入" / "返回类型.sun", "SE2001"),
    ("返回类型", "mbt", FIXTURES / "非法输入" / "返回类型.mbt", "SE2001"),
    ("未知字段", "sun", FIXTURES / "非法输入" / "未知字段.sun", "SE2009"),
    ("未知字段", "mbt", FIXTURES / "非法输入" / "未知字段.mbt", "SE2009"),
    ("词法错误", "sun", FIXTURES / "非法输入" / "词法错误.sun", "SL1001"),
    ("词法错误", "mbt", FIXTURES / "非法输入" / "词法错误.mbt", "SL2"),
]


def short_error(completed) -> str:
    codes = diagnostic_codes(completed)
    text = decode(completed.stderr).strip() or decode(completed.stdout).strip()
    if codes:
        return f"退出码={completed.returncode} 诊断码={codes} 输出={text[:220]}"
    return f"退出码={completed.returncode} 输出={text[:220]}"


def sun_check(sun: Path, target: str, path: Path):
    return run_cmd(
        [sun, "check", "--backend", "原生", "--target", target, path]
    )


def check_case(reporter: Reporter, sun: Path, case_id: str, lang: str, path: Path) -> None:
    completed = sun_check(sun, "windows-x86_64", path)
    if completed.returncode == 0 and not parse_diagnostics(completed):
        reporter.ok(f"{case_id}/{lang} check 通过")
    else:
        reporter.fail(
            f"{case_id}/{lang} check 通过",
            f"期望退出码 0 且无诊断；实际 {short_error(completed)}",
        )


def compile_and_run_case(
    reporter: Reporter,
    sun: Path,
    work: Path,
    case_id: str,
    lang: str,
    source: Path,
    expected_stdout: str,
    expected_exit: int,
) -> None:
    for target, use_wsl in selected_targets(
        (("windows-x86_64", False), ("linux-x86_64", True))
    ):
        project = make_project(
            work / f"{case_id}_{lang}_{target.split('-')[0]}",
            source,
            package_name="基础用例",
        )
        compiled, artifacts = build_project(sun, project, target)
        if compiled.returncode != 0 or not artifacts:
            reporter.fail(
                f"{case_id}/{lang} {target} 构建",
                f"期望生成产物；实际 {short_error(compiled)} 产物数={len(artifacts)}",
            )
            continue
        reporter.ok(f"{case_id}/{lang} {target} 构建")
        exe = artifacts[0]
        if use_wsl and not wsl_available():
            reporter.fail(
                f"{case_id}/{lang} {target} 运行", "环境缺少 wsl.exe"
            )
            continue
        try:
            ran = run_wsl(exe, timeout=60) if use_wsl else run_cmd([exe], timeout=60)
            actual_stdout = decode(ran.stdout)
            actual_stderr = decode(ran.stderr)
            reporter.check(
                ran.returncode == expected_exit
                and actual_stdout == expected_stdout
                and actual_stderr == "",
                f"{case_id}/{lang} {target} 运行",
                (
                    f"期望退出码={expected_exit} 标准输出={expected_stdout!r} 标准错误=''；"
                    f"实际退出码={ran.returncode} 标准输出={actual_stdout!r} 标准错误={actual_stderr!r}"
                ),
            )
        except Exception as exc:  # noqa: BLE001
            reporter.fail(
                f"{case_id}/{lang} {target} 运行", f"执行异常：{exc}"
            )


def run_copied_project(
    reporter: Reporter,
    sun: Path,
    work: Path,
    label: str,
    fixture: Path,
    expected_stdout: str,
    expected_exit: int,
) -> None:
    pkg = work / label
    if pkg.exists():
        shutil.rmtree(pkg)
    shutil.copytree(fixture, pkg)
    check = sun_check(sun, "windows-x86_64", pkg)
    if check.returncode == 0 and not parse_diagnostics(check):
        reporter.ok(f"{label} check 通过")
    else:
        reporter.fail(
            f"{label} check 通过",
            f"期望退出码 0 且无诊断；实际 {short_error(check)}",
        )
    for target, use_wsl in selected_targets(
        (("windows-x86_64", False), ("linux-x86_64", True))
    ):
        compiled, artifacts = build_project(sun, pkg, target)
        if compiled.returncode != 0 or not artifacts:
            reporter.fail(
                f"{label} {target} 构建",
                f"期望生成产物；实际 {short_error(compiled)} 产物数={len(artifacts)}",
            )
            continue
        reporter.ok(f"{label} {target} 构建")
        exe = artifacts[0]
        if use_wsl and not wsl_available():
            reporter.fail(f"{label} {target} 运行", "环境缺少 wsl.exe")
            continue
        ran = run_wsl(exe, timeout=60) if use_wsl else run_cmd([exe], timeout=60)
        out, err = decode(ran.stdout), decode(ran.stderr)
        reporter.check(
            ran.returncode == expected_exit and out == expected_stdout and err == "",
            f"{label} {target} 运行",
            (
                f"期望输出={expected_stdout!r} 退出码={expected_exit}；"
                f"实际输出={out!r} 退出码={ran.returncode} 标准错误={err!r}"
            ),
        )


def test_mixed_package(reporter: Reporter, sun: Path, work: Path) -> None:
    run_copied_project(
        reporter, sun, work, "混合包", FIXTURES / "混合包", "20\n", 0
    )


def test_mbt_exit_package(reporter: Reporter, sun: Path, work: Path) -> None:
    run_copied_project(
        reporter, sun, work, "退出码包", FIXTURES / "退出码包", "退出测试\n", 7
    )


def run_legal_case(
    reporter: Reporter,
    sun: Path,
    work: Path,
    case_id: str,
    lang: str,
    source: Path,
    expected_stdout: str,
    expected_exit: int,
) -> None:
    check_case(reporter, sun, case_id, lang, source)
    compile_and_run_case(
        reporter, sun, work, case_id, lang, source, expected_stdout, expected_exit
    )


def run_illegal_case(
    reporter: Reporter,
    sun: Path,
    work: Path,
    case_id: str,
    lang: str,
    path: Path,
    expected: str,
) -> None:
    completed = sun_check(sun, "windows-x86_64", path)
    diags = parse_diagnostics(completed)
    codes = [str(d.get("code", "")) for d in diags]
    has_error = any(d.get("severity") == "error" for d in diags)
    code_ok = bool(codes) and codes[0].startswith(expected)
    if completed.returncode == 0 or not has_error or not code_ok:
        reporter.fail(
            f"{case_id}/{lang} check 拒绝",
            (
                f"期望退出码非零且错误码以 {expected} 开头；实际退出码={completed.returncode} "
                f"诊断={diags[:1]} 文本={decode(completed.stderr)[:200]!r}"
            ),
        )
        return
    reporter.ok(f"{case_id}/{lang} check 拒绝（{codes[0]}）")
    project = make_project(
        work / f"非法_{case_id}_{lang}",
        path,
        package_name="非法用例",
    )
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    reporter.check(
        compiled.returncode != 0 and not artifacts,
        f"{case_id}/{lang} build 拒绝且无产物",
        f"期望非零退出码且无产物；实际退出码={compiled.returncode} 产物数={len(artifacts)}",
    )
