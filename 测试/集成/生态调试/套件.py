#!/usr/bin/env python3
"""生态调试套件：Debug/Repr 源码编译流程、视图方法与范围折叠的真实执行对照。

用例在 `用例/<名称>` 下给出正式工程布局（sun.mod、src/sun.pkg、src/main.mbt）；
套件按同一源码生成 sun 工程与 moonc 工程，比较构建产物的运行输出。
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
    decode,
    detail_of,
    diagnostic_codes,
    parse_diagnostics,
    isolated_moon_env,
    moon_executable,
    resolve_sun,
    run_cmd,
    write_file,
)

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "用例"
REPO_ROOT = HERE.parents[2]
DEBUG_IMPORT = "moonbitlang/core/debug"

# (用例名, 期望输出, moonc 导入列表, 是否要求 moonc 对照)
CASES = [
    (
        "视图码元",
        "298\n2\nAé\n",
        [],
        True,
    ),
    (
        "范围折叠",
        "10\n",
        [],
        True,
    ),
    (
        "错误捕获",
        "除数为零\n6\n除数为零\n0\n",
        [],
        True,
    ),
    (
        "派生调试",
        "{ label: \"unit\", count: 2 }\n"
        "{ inner: { label: \"unit\", count: 2 }, marker: 5 }\n"
        "Box(7)\n"
        "Box(7)\n"
        "{ inner: { label: \"nested\", count: 3 }, boxed: Box(42) }\n"
        "Circle(3)\n"
        "Rect(width=4, height=5)\n"
        "Labeled(name=\"r\", count=6)\n"
        "Empty\n"
        "Wrap(9)\n"
        "Both(10, 20)\n"
        "{ on: true, off: false }\n"
        "{ item: 7 }\n"
        "Some(9)\n"
        "[1, 2]\n",
        [DEBUG_IMPORT],
        True,
    ),
]


def _fixture_source(name: str) -> str:
    return (FIXTURES / name / "src" / "main.mbt").read_text(encoding="utf-8")


def _module_manifest(name: str) -> str:
    return (
        "# 模块清单\n[模块]\n"
        f'名称 = "{name}"\n'
        '版本 = "0.1.0"\n'
        '许可证 = "Apache-2.0"\n'
    )


def _package_manifest(imports: dict[str, str] | None, *, main: bool = True) -> str:
    lines = ["# 包清单", "[包]", '类型 = "' + ("可执行" if main else "库") + '"']
    if imports:
        lines.extend(["", "[导入]"])
        for path in sorted(imports):
            lines.append(f'"{path}" = "{imports[path]}"')
    return "\n".join(lines) + "\n"


def _write_sun_project(
    root: Path,
    name: str,
    imports: dict[str, str] | None,
) -> Path:
    if root.exists():
        shutil.rmtree(root)
    write_file(root / "sun.mod", _module_manifest(name))
    write_file(root / "src" / "sun.pkg", _package_manifest(imports))
    write_file(root / "src" / "main.mbt", _fixture_source(name))
    return root


def _write_moon_project(
    root: Path,
    name: str,
    imports: list[str],
) -> Path:
    """构造 moonc 对照工程；导入按用例需要声明。"""
    if root.exists():
        shutil.rmtree(root)
    write_file(
        root / "moon.mod",
        f'name = "debug-compare-{name}"\nversion = "0.1.0"\n',
    )
    import_block = ""
    if imports:
        import_block = "import {\n" + "".join(f'  "{path}",\n' for path in imports) + "}\n"
    write_file(
        root / "src" / "moon.pkg",
        'options("is-main": true)\n\n' + import_block,
    )
    write_file(root / "src" / "main.mbt", _fixture_source(name))
    return root


def _check_case(
    reporter: Reporter,
    sun: Path,
    work: Path,
    name: str,
    expected: str,
    imports: list[str],
    compare: bool,
) -> str:
    project = _write_sun_project(
        work / f"sun_{name}", name, {"moonbitlang/core/debug": "debug"} if imports else None,
    )
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(f"{name} 构建", f"期望生成产物；实际 {detail_of(compiled)}")
        return ""
    reporter.ok(f"{name} 构建")
    ran = run_cmd([artifacts[0]], timeout=60)
    out = decode(ran.stdout).replace("\r\n", "\n")
    reporter.check(
        ran.returncode == 0 and out == expected,
        f"{name} 运行",
        f"期望={expected!r}；实际={out!r} 退出码={ran.returncode}",
    )
    if compare:
        moon_project = _write_moon_project(work / f"moon_{name}", name, imports)
        moon_ran = run_cmd(
            [moon_executable(), "run", "src", "--target", "native"],
            cwd=moon_project,
            timeout=2400,
            env=isolated_moon_env(),
        )
        if moon_ran.returncode != 0:
            reporter.fail(f"{name} moonc 对照", f"moonc 运行失败：{detail_of(moon_ran)}")
        else:
            moon_out = decode(moon_ran.stdout).replace("\r\n", "\n")
            reporter.check(
                moon_out == out,
                f"{name} moonc 对照",
                f"moonc={moon_out!r}；sun={out!r}",
            )
    return out


def _check_debug_source_blocker(reporter: Reporter, sun: Path, work: Path) -> None:
    """校验 core/debug 源码编译流程：当前定位 pretty_print.mbt 的 render/to_repr 降级阻塞，修复后自动转为正向输出与 moonc 对照。"""
    project = _write_sun_project(
        work / "debug_source",
        "调试输出",
        {"moonbitlang/core/debug": "debug"},
    )
    compiled, artifacts = build_project(sun, project, "windows-x86_64", timeout=2400)
    if compiled.returncode == 0 and artifacts:
        ran = run_cmd([artifacts[0]], timeout=60)
        out = decode(ran.stdout).replace("\r\n", "\n")
        expected = "42\n42\n"
        reporter.check(
            ran.returncode == 0 and out == expected,
            "调试输出 运行",
            f"期望={expected!r}；实际={out!r} 退出码={ran.returncode}",
        )
        moon_project = _write_moon_project(
            work / "moon_调试输出", "调试输出", [DEBUG_IMPORT]
        )
        moon_ran = run_cmd(
            [moon_executable(), "run", "src", "--target", "native"],
            cwd=moon_project,
            timeout=2400,
            env=isolated_moon_env(),
        )
        if moon_ran.returncode != 0:
            reporter.fail(
                "调试输出 moonc 对照", f"moonc 运行失败：{detail_of(moon_ran)}"
            )
        else:
            moon_out = decode(moon_ran.stdout).replace("\r\n", "\n")
            reporter.check(
                moon_out == out,
                "调试输出 moonc 对照",
                f"moonc={moon_out!r}；sun={out!r}",
            )
        return
    diagnostics = parse_diagnostics(compiled)
    first = diagnostics[0] if diagnostics else {}
    first_file = str(first.get("file", "")).replace("\\", "/")
    first_message = str(first.get("message", ""))
    # 裸调用 @debug.debug(42) 避免 println(Unit) 的首条包装噪声，使阻塞落在
    # core/debug/pretty_print.mbt 的 render/to_repr 调用降级。
    reporter.check(
        compiled.returncode != 0
        and first.get("code") == "SI1002"
        and first_file.endswith("/core/debug/pretty_print.mbt")
        and ("render" in first_message or "to_repr" in first_message)
        and "中间表示" in first_message,
        "core/debug 源码阻塞定位",
        f"期望 SI1002 且首条来自 core/debug/pretty_print.mbt 的 render/to_repr 中间表示降级；"
        f"实际退出码={compiled.returncode} "
        f"码={first.get('code')!r} 文件={first_file!r} 消息={first_message!r}",
    )


def run(reporter: Reporter, sun: Path, work: Path) -> None:
    tasks = [
        partial(
            _check_case,
            sun=sun,
            work=work,
            name=name,
            expected=expected,
            imports=imports,
            compare=compare,
        )
        for name, expected, imports, compare in CASES
    ]
    tasks.append(partial(_check_debug_source_blocker, sun=sun, work=work))
    并发执行(reporter, tasks)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("生态调试")
    with WorkDir("eco-debug") as work:
        run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
