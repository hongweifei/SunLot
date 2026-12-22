#!/usr/bin/env python3
"""MoonBit 生态样本的编译、运行与 moonc 黑盒对照。

套件只依赖仓库测试辅助与已构建的 `sun`。核心包导入目前以明确诊断结束，
因此这里同时验证失败路径的诊断码，避免把不支持状态静默放过。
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


def _core_import_diagnostics(reporter: Reporter, sun: Path, work: Path, root: Path) -> None:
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
        codes = diagnostic_codes(completed)
        reporter.check(
            completed.returncode != 0
            and any(code.startswith(("SE", "SF")) for code in codes),
            f"核心包 {name} 明确诊断",
            f"期望非零退出码与 SE/SF 诊断；实际 {_detail(completed)}",
        )


def run(reporter: Reporter, sun: Path, work: Path) -> None:
    for label, fixture, expected in CASES:
        _run_sun_case(reporter, sun, work, label, fixture, expected)
    for label, source in COMPARE_SOURCES.items():
        _moonc_compare(reporter, sun, work, label, source)
    _core_import_diagnostics(reporter, sun, work, work.parent)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("MoonBit 生态兼容")
    with WorkDir("ecosystem") as work:
        run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
