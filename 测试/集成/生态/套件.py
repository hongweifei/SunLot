#!/usr/bin/env python3
"""MoonBit 生态样本的编译、运行与 moonc 运行结果对照。

套件只依赖仓库测试辅助与已构建的 `sun`。源码编译用例验证导入包函数体
由源码降级并链接执行，接口装载用例验证声明消费，黑盒用例与 moonc 对照输出。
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
    diagnostic_codes,
    make_project,
    isolated_moon_env,
    moon_executable,
    parse_diagnostics,
    resolve_sun,
    run_cmd,
    write_executable_project,
)

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "用例"

CASES = [
    ("标签参数", "标签参数", "3\n"),
    ("默认参数", "默认参数", "6\n"),
    ("方法分派", "方法分派", "点\n"),
    ("字符串构建", "字符串构建", "Moon!Bit\nfalse\ntrue\n"),
    ("特质对象", "特质对象", "hi Ann\n"),
    ("守卫局部函数", "守卫局部函数", "5\n0\n2\n"),
    ("派生结构体", "派生结构体", "{ x: 1, y: 2 }\ntrue\n0\n33\n{ x: 0, y: 0 }\n"),
    ("派生枚举", "派生枚举", "Empty\nOther\n0\nCircle(3)\nNothing\n"),
    ("核心调用", "核心调用", "-1\n1\n0\n3\n3\n"),
    ("源码调用", "源码调用", "2147483647\n-2147483648\n7\n7\n"),
    ("引用构造", "引用构造", "99\n文本\n"),
    ("隐藏符号", "隐藏符号", "42\n"),
    ("运算符特质", "运算符特质", "6\n7\n30\n-10\n2\n40\n2\n1\n11\n9\n2\n"),
    ("源码链接", "源码链接", "43\n"),
    ("源码签名", "源码签名", "3\n3\n1\n8\n3\n"),
    ("源码错误", "源码错误", "3\n7\n"),
    ("跨包错误", "跨包错误", "4\n7\n"),
    ("源码结果", "源码结果", "5\n"),
    ("同名构造调用", "同名构造调用", "0\n7\n"),
    ("元组结构体", "元组结构体", "1\n2\n42\n"),
    ("cmp调用", "cmp调用", "2\n2\n1\n1\n"),
    ("cmp回调", "cmp回调", "-2\n-2\n1\n-2\n"),
    ("cmp类型", "cmp类型", "0\n0\n1\n1\n0\n0\n0\n3\n"),
    ("跨包类型", "跨包类型", "4\n5\n9\n4\n5\n11\n17\n7\n0\n0\n"),
    ("泛型派生", "泛型派生", "false\n-1\nfalse\n-1\nOne(5)\n"),
    ("泛型嵌套", "泛型嵌套", "true\nfalse\n-1\n{ 0: { 0: 1 } }\n"),
    ("特性扩展", "特性扩展", "3\n5\n2\n2\n2\n2\n1\n0\n1\n"),
    ("语法扩展", "语法扩展", "16\npositive\n6\n80\n20\n16\n65\n"),
    ("局部控制流", "局部控制流", "10\n4\n4\nalpha\n"),
    ("泛型特质", "泛型特质", "Box(7)\n7\n"),
    ("扩展操作", "扩展操作", "新键\n42\n3\n0\n2\n9\n右\n"),
    (
        "JSON往返",
        "JSON往返",
        "true\n1\nfalse\n1\nnull\n1\n\"x\"\n1\n[true,false,null,\"x\"]\n1\n[]\n1\n{}\n1\n"
        "1\n1\n-1250\n1\n{\"a\":true}\n1\n"
        "1\n1\n1\n1\n1\n1\n0\n{}\n[null,false]\n"
        "{\"a\":true}\n{\"a\":[true,false],\"b\":{\"c\":\"x\"}}\n1\n1\n",
    ),
]

CORE_IMPORTS = [
    ("builtin", "moonbitlang/core/builtin"),
    ("string", "moonbitlang/core/string"),
    ("array", "moonbitlang/core/array"),
    ("cmp", "moonbitlang/core/cmp"),
    ("debug", "moonbitlang/core/debug"),
    ("json", "moonbitlang/core/json"),
]

COMPARE_SOURCES = {
    "标签参数": (
        "fn add(x : Int32, y~ : Int32) -> Int32 { x + y }\n"
        "fn main { println(add(1, y=2)) }\n"
    ),
    "默认参数": (
        "fn with_default(x : Int32, y~ : Int32 = 5) -> Int32 { x + y }\n"
        "fn main { println(with_default(1)) }\n"
    ),
}


def _write_core_project(work: Path, name: str, package: str) -> Path:
    return write_executable_project(
        work / f"core_{name}",
        f"生态{name}",
        source="fn main { println(1) }\n",
        imports={package: "core"},
        source_name="main.mbt",
        description=None,
    )


def _run_sun_case(reporter: Reporter, sun: Path, work: Path, label: str, fixture: str, expected: str) -> None:
    project = make_project(work / f"case_{label}", FIXTURES / fixture / "main.mbt")
    manifest = FIXTURES / fixture / "sun.pkg"
    if manifest.is_file():
        shutil.copyfile(manifest, project / "src" / "sun.pkg")
    vendored = FIXTURES / fixture / "third_party"
    install_vendored_packages(project, vendored)
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(f"{label} 构建", f"期望生成产物；实际 {detail_of(compiled)}")
        return
    reporter.ok(f"{label} 构建")
    ran = run_cmd([artifacts[0]], timeout=60)
    out = decode(ran.stdout)
    reporter.check(
        ran.returncode == 0 and out == expected,
        f"{label} 运行",
        f"期望输出={expected!r} 退出码=0；实际输出={out!r} 退出码={ran.returncode}",
    )


def _moonc_compare(reporter: Reporter, sun: Path, work: Path, label: str, source: str) -> None:
    moon = moon_executable()
    project = work / f"moonc_{label}"
    if project.exists():
        shutil.rmtree(project)
    (project / "src").mkdir(parents=True)
    (project / "moon.mod").write_text(
        'name = "eco-compare"\nversion = "0.1.0"\n', encoding="utf-8"
    )
    (project / "src" / "moon.pkg").write_text(
        'options(\n  "is-main": true,\n)\n', encoding="utf-8"
    )
    (project / "src" / "main.mbt").write_text(source, encoding="utf-8")
    env = isolated_moon_env()
    completed = run_cmd(
        [moon, "run", "src", "--target", "native"],
        cwd=project,
        timeout=2400,
        env=env,
    )
    if completed.returncode != 0:
        reporter.fail(
            f"{label} moonc 对照",
            f"moonc 未能运行样本：{detail_of(completed)}",
        )
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    sun_project = make_project(work / f"moonc_{label}_sun", FIXTURES / label / "main.mbt")
    compiled, artifacts = build_project(sun, sun_project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(f"{label} moonc 对照", f"sun 构建失败：{detail_of(compiled)}")
        return
    ran = run_cmd([artifacts[0]], timeout=60)
    actual = decode(ran.stdout).replace("\r\n", "\n")
    reporter.check(
        ran.returncode == completed.returncode and actual == expected,
        f"{label} moonc 对照",
        (
            f"moonc 输出={expected!r} 退出码={completed.returncode}；"
            f"sun 输出={actual!r} 退出码={ran.returncode}"
        ),
    )


def _compare_source_result(reporter: Reporter, sun: Path, work: Path) -> None:
    fixture = FIXTURES / "源码结果"
    project = make_project(work / "source_result_sun", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail("源码结果 moonc 对照", f"sun 构建失败：{detail_of(compiled)}")
        return
    ran = run_cmd([artifacts[0]], timeout=60)
    actual = decode(ran.stdout).replace("\r\n", "\n")
    moon_project = work / "source_result_moon"
    if moon_project.exists():
        shutil.rmtree(moon_project)
    (moon_project / "src").mkdir(parents=True)
    (moon_project / "moon.mod").write_text(
        'name = "source-result"\nversion = "0.1.0"\n', encoding="utf-8"
    )
    (moon_project / "src" / "moon.pkg").write_text(
        'options("is-main": true)\n\n'
        'import {\n  "moonbitlang/core/result",\n}\n',
        encoding="utf-8",
    )
    (moon_project / "src" / "main.mbt").write_text(
        (fixture / "main.mbt").read_text(encoding="utf-8"), encoding="utf-8"
    )
    completed = run_cmd(
        [moon_executable(), "run", "src", "--target", "native"],
        cwd=moon_project,
        timeout=2400,
        env=isolated_moon_env(),
    )
    if completed.returncode != 0:
        reporter.fail("源码结果 moonc 对照", f"moonc 运行失败：{detail_of(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(
        actual == expected and ran.returncode == completed.returncode,
        "源码结果 moonc 对照",
        f"moonc 输出={expected!r}；sun 输出={actual!r}",
    )


def _compare_cross_package_error(reporter: Reporter, sun: Path, work: Path) -> None:
    fixture = FIXTURES / "跨包错误"
    project = make_project(work / "cross_package_error_sun", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    install_vendored_packages(project, fixture / "third_party")
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail("跨包错误 moonc 对照", f"sun 构建失败：{detail_of(compiled)}")
        return
    ran = run_cmd([artifacts[0]], timeout=60)
    actual = decode(ran.stdout).replace("\r\n", "\n")
    moon_project = work / "cross_package_error_moon"
    if moon_project.exists():
        shutil.rmtree(moon_project)
    (moon_project / "err").mkdir(parents=True)
    (moon_project / "main").mkdir(parents=True)
    (moon_project / "moon.mod").write_text(
        'name = "moonbitlang/itest"\nversion = "0.1.0"\n', encoding="utf-8"
    )
    (moon_project / "err" / "moon.pkg").write_text("", encoding="utf-8")
    shutil.copyfile(
        fixture / "third_party" / "moonbitlang" / "itest" / "err" / "err.mbt",
        moon_project / "err" / "err.mbt",
    )
    (moon_project / "main" / "moon.pkg").write_text(
        'options("is-main": true)\n\n'
        'import {\n  "moonbitlang/itest/err",\n}\n',
        encoding="utf-8",
    )
    shutil.copyfile(
        fixture / "main.mbt", moon_project / "main" / "main.mbt",
    )
    completed = run_cmd(
        [moon_executable(), "run", "main", "--target", "native"],
        cwd=moon_project,
        timeout=2400,
        env=isolated_moon_env(),
    )
    if completed.returncode != 0:
        reporter.fail("跨包错误 moonc 对照", f"moonc 运行失败：{detail_of(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(
        actual == expected and ran.returncode == completed.returncode,
        "跨包错误 moonc 对照",
        f"moonc 输出={expected!r}；sun 输出={actual!r}",
    )


def _source_blocker_checks(reporter: Reporter, sun: Path, work: Path, root: Path) -> None:
    cases: list[tuple[str, str, str, str, set[str]]] = []
    for name, package, project_name, source, expected_codes in cases:
        project = _write_core_project(work, project_name, package)
        (project / "src" / "main.mbt").write_text(source, encoding="utf-8")
        completed = run_cmd(
            [
                sun,
                "build",
                "--backend",
                "原生",
                "--target",
                "windows-x86_64",
                str(project),
            ],
            cwd=root,
            timeout=2400,
        )
        codes = set(diagnostic_codes(completed))
        ok = completed.returncode != 0 and expected_codes <= codes
        reporter.check(
            ok,
            f"源码包 {name} 显式阻塞",
            (
                f"期望失败且诊断包含 {sorted(expected_codes)}；实际退出码={completed.returncode} "
                f"诊断码={sorted(codes)}"
            ),
        )


def _compare_source_call(reporter: Reporter, sun: Path, work: Path) -> None:
    fixture = FIXTURES / "源码调用"
    project = make_project(work / "source_call_sun", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail("源码调用 moonc 对照", f"sun 构建失败：{detail_of(compiled)}")
        return
    ran = run_cmd([artifacts[0]], timeout=60)
    actual = decode(ran.stdout).replace("\r\n", "\n")
    moon_project = work / "source_call_moon"
    if moon_project.exists():
        shutil.rmtree(moon_project)
    (moon_project / "src").mkdir(parents=True)
    (moon_project / "moon.mod").write_text(
        'name = "source-call"\nversion = "0.1.0"\n', encoding="utf-8"
    )
    (moon_project / "src" / "moon.pkg").write_text(
        'options("is-main": true)\n\n'
        'import {\n  "moonbitlang/core/int",\n}\n',
        encoding="utf-8",
    )
    (moon_project / "src" / "main.mbt").write_text(
        (fixture / "main.mbt").read_text(encoding="utf-8"), encoding="utf-8"
    )
    completed = run_cmd(
        [moon_executable(), "run", "src", "--target", "native"],
        cwd=moon_project,
        timeout=2400,
        env=isolated_moon_env(),
    )
    if completed.returncode != 0:
        reporter.fail("源码调用 moonc 对照", f"moonc 运行失败：{detail_of(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(
        actual == expected and ran.returncode == completed.returncode,
        "源码调用 moonc 对照",
        f"moonc 输出={expected!r}；sun 输出={actual!r}",
    )


def _compare_json_fixture(
    reporter: Reporter, sun: Path, work: Path, fixture_name: str = "JSON往返"
) -> None:
    fixture = FIXTURES / fixture_name
    project = make_project(work / f"json_compare_{fixture_name}_sun", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    compiled, artifacts = build_project(sun, project, "windows-x86_64", timeout=2400)
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(f"{fixture_name} moonc 对照", f"sun 构建失败：{detail_of(compiled)}")
        return
    ran = run_cmd([artifacts[0]], timeout=60)
    actual = decode(ran.stdout).replace("\r\n", "\n")
    moon_project = work / f"json_compare_{fixture_name}_moon"
    if moon_project.exists():
        shutil.rmtree(moon_project)
    (moon_project / "src").mkdir(parents=True)
    (moon_project / "moon.mod").write_text(
        'name = "json-compare"\nversion = "0.1.0"\n', encoding="utf-8"
    )
    (moon_project / "src" / "moon.pkg").write_text(
        'options("is-main": true)\n\n'
        'import {\n  "moonbitlang/core/json",\n}\n',
        encoding="utf-8",
    )
    shutil.copyfile(fixture / "main.mbt", moon_project / "src" / "main.mbt")
    completed = run_cmd(
        [moon_executable(), "run", "src", "--target", "native"],
        cwd=moon_project,
        timeout=2400,
        env=isolated_moon_env(),
    )
    if completed.returncode != 0:
        reporter.fail(f"{fixture_name} moonc 对照", f"moonc 运行失败：{detail_of(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(
        actual == expected and ran.returncode == completed.returncode,
        f"{fixture_name} moonc 对照",
        f"moonc 输出={expected!r}；sun 输出={actual!r}",
    )


def _simd_interface_case(
    reporter: Reporter,
    sun: Path,
    work: Path,
    root: Path,
) -> None:
    """校验 @simd 接口语义消费；源码降级阻塞由 despec 修复后自动转为运行对照。"""
    fixture = FIXTURES / "向量接口"
    project = make_project(work / "simd_interface_sun", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    checked = run_cmd(
        [sun, "check", "--backend", "原生", "--target", "windows-x86_64", str(project)],
        cwd=root,
        timeout=2400,
    )
    reporter.check(
        checked.returncode == 0,
        "向量接口 语义检查",
        f"期望检查通过；实际 {detail_of(checked)}",
    )
    compiled, artifacts = build_project(sun, project, "windows-x86_64", timeout=2400)
    if compiled.returncode == 0 and artifacts:
        ran = run_cmd([artifacts[0]], timeout=60)
        out = decode(ran.stdout).replace("\r\n", "\n")
        expected = (
            "2\n1069547520\n4609434218613702656\n"
            "3217031168\n3217031168\n7\n3\n4\n"
        )
        reporter.check(
            ran.returncode == 0 and out == expected,
            "向量接口 运行",
            f"期望={expected!r}；实际={out!r} 退出码={ran.returncode}",
        )
        moon_project = work / "simd_interface_moon"
        if moon_project.exists():
            shutil.rmtree(moon_project)
        (moon_project / "src").mkdir(parents=True)
        (moon_project / "moon.mod").write_text(
            'name = "simd-compare"\nversion = "0.1.0"\n', encoding="utf-8"
        )
        (moon_project / "src" / "moon.pkg").write_text(
            'options(\n  "is-main": true,\n)\n\n'
            'import {\n  "moonbitlang/core/simd",\n  "moonbitlang/core/float",\n}\n',
            encoding="utf-8",
        )
        shutil.copyfile(
            fixture / "main.mbt", moon_project / "src" / "main.mbt"
        )
        moon_ran = run_cmd(
            [moon_executable(), "run", "src", "--target", "native"],
            cwd=moon_project,
            timeout=2400,
            env=isolated_moon_env(),
        )
        if moon_ran.returncode != 0:
            reporter.fail(
                "向量接口 moonc 对照",
                f"moonc 运行失败：{detail_of(moon_ran)}",
            )
            return
        moon_out = decode(moon_ran.stdout).replace("\r\n", "\n")
        reporter.check(
            moon_out == out and moon_ran.returncode == ran.returncode,
            "向量接口 moonc 对照",
            f"moonc={moon_out!r}；sun={out!r}",
        )
        return
    diagnostics = parse_diagnostics(compiled)
    first = diagnostics[0] if diagnostics else {}
    first_code = str(first.get("code", ""))
    first_message = str(first.get("message", ""))
    # 语义处理流程已可用；源码降级若再次受阻，允许阻塞随 despec 进展前移，
    # 但必须仍是降级或 IR 校验诊断，不能退化为语义检查错误。
    reporter.check(
        first_code in ("SI1001", "SI1002")
        and "中间表示" in first_message,
        "向量接口 源码降级阻塞定位",
        f"期望 SI1001/SI1002 且来自中间表示降级；实际码={first_code!r} "
        f"消息={first_message!r}",
    )


def _core_import_case(
    reporter: Reporter,
    sun: Path,
    work: Path,
    root: Path,
    name: str,
    package: str,
) -> None:
    project = _write_core_project(work, name, package)
    completed = run_cmd(
        [
            sun,
            "check",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            str(project),
        ],
        cwd=root,
        timeout=2400,
    )
    diagnostics = parse_diagnostics(completed)
    has_error = any(item.get("severity") == "error" for item in diagnostics)
    reporter.check(
        completed.returncode == 0 and not has_error,
        f"核心包 {name} 接口装载",
        f"期望检查通过且无错误诊断；实际 {detail_of(completed)}",
    )


def _check_hidden_symbol_error(
    reporter: Reporter, sun: Path, work: Path, root: Path
) -> None:
    fixture = FIXTURES / "隐藏符号错误"
    project = make_project(work / "hidden_symbol_error", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    install_vendored_packages(project, fixture / "third_party")
    completed = run_cmd(
        [
            sun,
            "check",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            str(project),
        ],
        cwd=root,
        timeout=2400,
    )
    diagnostics = parse_diagnostics(completed)
    syntax_errors = [
        item
        for item in diagnostics
        if item.get("severity") == "error"
        and item.get("code") == "SL2002"
        and "broken.mbt" in str(item.get("file", "")).replace("\\", "/")
    ]
    reporter.check(
        completed.returncode != 0 and len(syntax_errors) > 0,
        "隐藏符号错误 检查不被吞掉",
        "期望 #doc(hidden) 依赖源码装载失败且保留 SL2002 诊断；"
        f"实际退出码={completed.returncode} 诊断={detail_of(completed)}",
    )


def _compare_core(reporter: Reporter, sun: Path, work: Path) -> None:
    fixture = FIXTURES / "核心调用"
    project = make_project(work / "core_compare_sun", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail("核心调用 moonc 对照", f"sun 构建失败：{detail_of(compiled)}")
        return
    ran = run_cmd([artifacts[0]], timeout=60)
    actual = decode(ran.stdout).replace("\r\n", "\n")
    moon_project = work / "core_compare_moon"
    if moon_project.exists():
        shutil.rmtree(moon_project)
    (moon_project / "src").mkdir(parents=True)
    (moon_project / "moon.mod").write_text(
        'name = "core-compare"\nversion = "0.1.0"\n', encoding="utf-8"
    )
    (moon_project / "src" / "moon.pkg").write_text(
        'options(\n  "is-main": true,\n)\n\n'
        'import {\n  "moonbitlang/core/builtin",\n}\n',
        encoding="utf-8",
    )
    (moon_project / "src" / "main.mbt").write_text(
        (fixture / "main.mbt").read_text(encoding="utf-8"), encoding="utf-8"
    )
    completed = run_cmd(
        [moon_executable(), "run", "src", "--target", "native"],
        cwd=moon_project,
        timeout=2400,
        env=isolated_moon_env(),
    )
    if completed.returncode != 0:
        reporter.fail("核心调用 moonc 对照", f"moonc 运行失败：{detail_of(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(
        actual == expected and ran.returncode == completed.returncode,
        "核心调用 moonc 对照",
        f"moonc 输出={expected!r}；sun 输出={actual!r}",
    )


def _compare_cmp_source_case(
    reporter: Reporter,
    sun: Path,
    work: Path,
    fixture_name: str,
    label: str,
    moon_import: str = "moonbitlang/core/cmp",
) -> None:
    fixture = FIXTURES / fixture_name
    project = make_project(work / f"{fixture_name}_sun", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(label, f"sun 构建失败：{detail_of(compiled)}")
        return
    ran = run_cmd([artifacts[0]], timeout=60)
    actual = decode(ran.stdout).replace("\r\n", "\n")
    moon_project = work / f"{fixture_name}_moon"
    if moon_project.exists():
        shutil.rmtree(moon_project)
    (moon_project / "src").mkdir(parents=True)
    (moon_project / "moon.mod").write_text(
        'name = "cmp-source"\nversion = "0.1.0"\n', encoding="utf-8"
    )
    (moon_project / "src" / "moon.pkg").write_text(
        'options("is-main": true)\n\n'
        f'import {{\n  "{moon_import}",\n}}\n',
        encoding="utf-8",
    )
    (moon_project / "src" / "main.mbt").write_text(
        (fixture / "main.mbt").read_text(encoding="utf-8"), encoding="utf-8"
    )
    completed = run_cmd(
        [moon_executable(), "run", "src", "--target", "native"],
        cwd=moon_project,
        timeout=2400,
        env=isolated_moon_env(),
    )
    if completed.returncode != 0:
        reporter.fail(label, f"moonc 运行失败：{detail_of(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(
        actual == expected and ran.returncode == completed.returncode,
        label,
        f"moonc 输出={expected!r}；sun 输出={actual!r}",
    )


def run(reporter: Reporter, sun: Path, work: Path) -> None:
    tasks = [
        partial(
            _run_sun_case,
            sun=sun,
            work=work,
            label=label,
            fixture=fixture,
            expected=expected,
        )
        for label, fixture, expected in CASES
    ]
    tasks.extend(
        partial(_moonc_compare, sun=sun, work=work, label=label, source=source)
        for label, source in COMPARE_SOURCES.items()
    )
    tasks.append(partial(_compare_core, sun=sun, work=work))
    tasks.extend(
        partial(
            _compare_cmp_source_case,
            sun=sun,
            work=work,
            fixture_name=fixture_name,
            label=(
                "cmp 源码调用 moonc 对照"
                if fixture_name == "cmp调用"
                else f"{fixture_name} moonc 对照"
            ),
        )
        for fixture_name in ("cmp调用", "cmp回调", "cmp类型")
    )
    tasks.append(
        partial(
            _compare_cmp_source_case,
            sun=sun,
            work=work,
            fixture_name="BigInt运算",
            label="BigInt 运算 moonc 对照",
            moon_import="moonbitlang/core/bigint",
        )
    )
    tasks.append(partial(_compare_source_call, sun=sun, work=work))
    tasks.append(partial(_compare_source_result, sun=sun, work=work))
    tasks.append(partial(_compare_cross_package_error, sun=sun, work=work))
    for json_fixture in ("JSON往返", "JSON对象"):
        tasks.append(
            partial(
                _compare_json_fixture,
                sun=sun,
                work=work,
                fixture_name=json_fixture,
            )
        )
    for label in ("特性扩展", "语法扩展", "局部控制流", "泛型特质", "扩展操作"):
        tasks.append(
            partial(
                _moonc_compare,
                sun=sun,
                work=work,
                label=label,
                source=(FIXTURES / label / "main.mbt").read_text(encoding="utf-8"),
            )
        )
    tasks.append(
        partial(_source_blocker_checks, sun=sun, work=work, root=work.parent)
    )
    tasks.append(
        partial(
            _check_hidden_symbol_error,
            sun=sun,
            work=work,
            root=work.parent,
        )
    )
    tasks.append(partial(_simd_interface_case, sun=sun, work=work, root=work.parent))
    tasks.extend(
        partial(
            _core_import_case,
            sun=sun,
            work=work,
            root=work.parent,
            name=name,
            package=package,
        )
        for name, package in CORE_IMPORTS
    )
    并发执行(reporter, tasks)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("MoonBit 生态兼容")
    with WorkDir("ecosystem") as work:
        run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
