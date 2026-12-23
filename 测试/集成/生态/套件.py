#!/usr/bin/env python3
"""MoonBit 生态样本的编译、运行与 moonc 黑盒对照。

套件只依赖仓库测试辅助与已构建的 `sun`。源码编译用例验证导入包函数体
由源码降级并链接执行，接口装载用例验证声明消费，黑盒用例与 moonc 对照输出。
"""

from __future__ import annotations

import shutil
from pathlib import Path

from 辅助 import (
    Reporter,
    WorkDir,
    build_project,
    decode,
    diagnostic_codes,
    make_project,
    moon_executable,
    moon_home,
    parse_diagnostics,
    resolve_sun,
    run_cmd,
)

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "用例"

CASES = [
    ("标签参数", "标签参数", "3\n"),
    ("默认参数", "默认参数", "6\n"),
    ("方法分派", "方法分派", "点\n"),
    ("字符串构建", "字符串构建", "Moon!Bit\n假\n真\n"),
    ("特质对象", "特质对象", "hi Ann\n"),
    ("守卫局部函数", "守卫局部函数", "5\n0\n2\n"),
    ("派生结构体", "派生结构体", "{ x: 1, y: 2 }\n真\n0\n33\n{ x: 0, y: 0 }\n"),
    ("派生枚举", "派生枚举", "Empty\nOther\n0\nCircle(3)\nNothing\n"),
    ("核心调用", "核心调用", "-1\n1\n0\n3\n3\n"),
    ("源码调用", "源码调用", "2147483647\n-2147483648\n7\n7\n"),
    ("源码链接", "源码链接", "43\n"),
    ("源码签名", "源码签名", "3\n3\n1\n8\n3\n"),
    ("源码错误", "源码错误", "3\n7\n"),
    ("跨包错误", "跨包错误", "4\n7\n"),
    ("源码结果", "源码结果", "5\n"),
    ("元组结构体", "元组结构体", "1\n2\n42\n"),
    ("cmp调用", "cmp调用", "2\n2\n1\n1\n"),
    ("cmp回调", "cmp回调", "-2\n-2\n1\n-2\n"),
    ("cmp类型", "cmp类型", "0\n0\n1\n1\n0\n0\n0\n3\n"),
    ("跨包类型", "跨包类型", "4\n5\n9\n4\n5\n11\n17\n7\n0\n0\n"),
    ("泛型派生", "泛型派生", "假\n-1\n假\n-1\nOne(5)\n"),
    ("泛型嵌套", "泛型嵌套", "真\n假\n-1\n{ 0: { 0: 1 } }\n"),
    ("特性扩展", "特性扩展", "3\n5\n2\n2\n2\n2\n1\n0\n1\n"),
    ("语法扩展", "语法扩展", "16\npositive\n6\n80\n20\n16\n65\n"),
    ("局部控制流", "局部控制流", "10\n4\n4\nalpha\n"),
    ("泛型特质", "泛型特质", "Box(7)\n7\n"),
    ("扩展操作", "扩展操作", "新键\n42\n3\n0\n2\n9\n右\n"),
]

CORE_IMPORTS = [
    ("builtin", "moonbitlang/core/builtin"),
    ("string", "moonbitlang/core/string"),
    ("array", "moonbitlang/core/array"),
    ("cmp", "moonbitlang/core/cmp"),
    ("debug", "moonbitlang/core/debug"),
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


def _detail(completed) -> str:
    return (
        f"退出码={completed.returncode} 诊断={parse_diagnostics(completed)[:2]} "
        f"输出={decode(completed.stderr + completed.stdout)[:300]!r}"
    )


def _write_core_project(work: Path, name: str, package: str) -> Path:
    project = work / f"core_{name}"
    if project.exists():
        shutil.rmtree(project)
    (project / "src").mkdir(parents=True)
    (project / "sun.mod").write_text(
        "# 模块清单\n[模块]\n"
        f'名称 = "生态{name}"\n版本 = "0.1.0"\n许可证 = "Apache-2.0"\n',
        encoding="utf-8",
    )
    (project / "src" / "sun.pkg").write_text(
        "# 包清单\n[包]\n类型 = \"可执行\"\n\n[导入]\n"
        f'"{package}" = "core"\n',
        encoding="utf-8",
    )
    (project / "src" / "main.mbt").write_text(
        "fn main { println(1) }\n", encoding="utf-8"
    )
    return project


def _run_sun_case(reporter: Reporter, sun: Path, work: Path, label: str, fixture: str, expected: str) -> None:
    project = make_project(work / f"case_{label}", FIXTURES / fixture / "main.mbt")
    manifest = FIXTURES / fixture / "sun.pkg"
    if manifest.is_file():
        shutil.copyfile(manifest, project / "src" / "sun.pkg")
    third_party = FIXTURES / fixture / "third_party"
    if third_party.is_dir():
        shutil.copytree(third_party, project / "third_party")
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(f"{label} 构建", f"期望生成产物；实际 {_detail(compiled)}")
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
    env = {"MOON_HOME": str(moon_home())}
    completed = run_cmd(
        [moon, "run", "src", "--target", "native"],
        cwd=project,
        timeout=300,
        env=env,
    )
    if completed.returncode != 0:
        reporter.fail(
            f"{label} moonc 对照",
            f"moonc 未能运行样本：{_detail(completed)}",
        )
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    sun_project = make_project(work / f"moonc_{label}_sun", FIXTURES / label / "main.mbt")
    compiled, artifacts = build_project(sun, sun_project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(f"{label} moonc 对照", f"sun 构建失败：{_detail(compiled)}")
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
        reporter.fail("源码结果 moonc 对照", f"sun 构建失败：{_detail(compiled)}")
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
        timeout=300,
        env={"MOON_HOME": str(moon_home())},
    )
    if completed.returncode != 0:
        reporter.fail("源码结果 moonc 对照", f"moonc 运行失败：{_detail(completed)}")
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
    shutil.copytree(
        fixture / "third_party", project / "third_party",
    )
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail("跨包错误 moonc 对照", f"sun 构建失败：{_detail(compiled)}")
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
        timeout=300,
        env={"MOON_HOME": str(moon_home())},
    )
    if completed.returncode != 0:
        reporter.fail("跨包错误 moonc 对照", f"moonc 运行失败：{_detail(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(
        actual == expected and ran.returncode == completed.returncode,
        "跨包错误 moonc 对照",
        f"moonc 输出={expected!r}；sun 输出={actual!r}",
    )


def _source_blocker_checks(reporter: Reporter, sun: Path, work: Path, root: Path) -> None:
    cases = [
        (
            "debug",
            "moonbitlang/core/debug",
            "package_debug",
            "fn main { println(@core.to_string(1)) }\n",
            {"SE2017"},
        ),
    ]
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
            timeout=120,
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
        reporter.fail("源码调用 moonc 对照", f"sun 构建失败：{_detail(compiled)}")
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
        timeout=300,
        env={"MOON_HOME": str(moon_home())},
    )
    if completed.returncode != 0:
        reporter.fail("源码调用 moonc 对照", f"moonc 运行失败：{_detail(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(
        actual == expected and ran.returncode == completed.returncode,
        "源码调用 moonc 对照",
        f"moonc 输出={expected!r}；sun 输出={actual!r}",
    )


def _core_import_checks(reporter: Reporter, sun: Path, work: Path, root: Path) -> None:
    for name, package in CORE_IMPORTS:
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
            timeout=120,
        )
        diagnostics = parse_diagnostics(completed)
        has_error = any(item.get("severity") == "error" for item in diagnostics)
        reporter.check(
            completed.returncode == 0 and not has_error,
            f"核心包 {name} 接口装载",
            f"期望检查通过且无错误诊断；实际 {_detail(completed)}",
        )


def _compare_core(reporter: Reporter, sun: Path, work: Path) -> None:
    fixture = FIXTURES / "核心调用"
    project = make_project(work / "core_compare_sun", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail("核心调用 moonc 对照", f"sun 构建失败：{_detail(compiled)}")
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
        timeout=300,
        env={"MOON_HOME": str(moon_home())},
    )
    if completed.returncode != 0:
        reporter.fail("核心调用 moonc 对照", f"moonc 运行失败：{_detail(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(
        actual == expected and ran.returncode == completed.returncode,
        "核心调用 moonc 对照",
        f"moonc 输出={expected!r}；sun 输出={actual!r}",
    )


def _compare_cmp_source(reporter: Reporter, sun: Path, work: Path) -> None:
    for fixture_name in ["cmp调用", "cmp回调", "cmp类型"]:
        label = (
            "cmp 源码调用 moonc 对照"
            if fixture_name == "cmp调用"
            else f"{fixture_name} moonc 对照"
        )
        fixture = FIXTURES / fixture_name
        project = make_project(work / f"{fixture_name}_sun", fixture / "main.mbt")
        shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
        compiled, artifacts = build_project(sun, project, "windows-x86_64")
        if compiled.returncode != 0 or not artifacts:
            reporter.fail(label, f"sun 构建失败：{_detail(compiled)}")
            continue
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
            'import {\n  "moonbitlang/core/cmp",\n}\n',
            encoding="utf-8",
        )
        (moon_project / "src" / "main.mbt").write_text(
            (fixture / "main.mbt").read_text(encoding="utf-8"), encoding="utf-8"
        )
        completed = run_cmd(
            [moon_executable(), "run", "src", "--target", "native"],
            cwd=moon_project,
            timeout=300,
            env={"MOON_HOME": str(moon_home())},
        )
        if completed.returncode != 0:
            reporter.fail(label, f"moonc 运行失败：{_detail(completed)}")
            continue
        expected = decode(completed.stdout).replace("\r\n", "\n")
        reporter.check(
            actual == expected and ran.returncode == completed.returncode,
            label,
            f"moonc 输出={expected!r}；sun 输出={actual!r}",
        )


def run(reporter: Reporter, sun: Path, work: Path) -> None:
    for label, fixture, expected in CASES:
        _run_sun_case(reporter, sun, work, label, fixture, expected)
    for label, source in COMPARE_SOURCES.items():
        _moonc_compare(reporter, sun, work, label, source)
    _compare_core(reporter, sun, work)
    _compare_cmp_source(reporter, sun, work)
    _compare_source_call(reporter, sun, work)
    _compare_source_result(reporter, sun, work)
    _compare_cross_package_error(reporter, sun, work)
    _moonc_compare(
        reporter,
        sun,
        work,
        "特性扩展",
        (FIXTURES / "特性扩展" / "main.mbt").read_text(encoding="utf-8"),
    )
    _moonc_compare(
        reporter,
        sun,
        work,
        "语法扩展",
        (FIXTURES / "语法扩展" / "main.mbt").read_text(encoding="utf-8"),
    )
    _moonc_compare(
        reporter,
        sun,
        work,
        "局部控制流",
        (FIXTURES / "局部控制流" / "main.mbt").read_text(encoding="utf-8"),
    )
    _moonc_compare(
        reporter,
        sun,
        work,
        "泛型特质",
        (FIXTURES / "泛型特质" / "main.mbt").read_text(encoding="utf-8"),
    )
    _moonc_compare(
        reporter,
        sun,
        work,
        "扩展操作",
        (FIXTURES / "扩展操作" / "main.mbt").read_text(encoding="utf-8"),
    )
    _source_blocker_checks(reporter, sun, work, work.parent)
    _core_import_checks(reporter, sun, work, work.parent)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("MoonBit 生态兼容")
    with WorkDir("ecosystem") as work:
        run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
