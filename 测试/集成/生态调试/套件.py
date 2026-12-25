#!/usr/bin/env python3
"""生态调试套件：Debug/Repr 源码流程、视图方法与范围折叠的真实执行对照。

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
]

DEBUG_IMPORT = "moonbitlang/core/debug"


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
            timeout=300,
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
    """core/debug 源码流程当前的真实阻塞诊断；源码可编译通过时撤销本项。"""
    project = _write_sun_project(work / "debug_source", "视图码元", None)
    write_file(
        project / "src" / "sun.pkg",
        _package_manifest({"moonbitlang/core/debug": "debug"}),
    )
    write_file(project / "src" / "main.mbt", "fn main {\n  println(@debug.debug(42))\n}\n")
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
        cwd=REPO_ROOT,
        timeout=300,
    )
    diagnostics = parse_diagnostics(completed)
    first = diagnostics[0] if diagnostics else {}
    first_file = str(first.get("file", "")).replace("\\", "/")
    first_message = str(first.get("message", ""))
    # 当前首因是 core/debug 传递拉入的 core/json 源码函数降级诊断；
    # 固定码值与首条消息，避免阻塞漂移被“只断言失败”静默放过。
    reporter.check(
        completed.returncode != 0
        and first.get("code") == "SI1002"
        and first_file.endswith("/json/from_json.mbt")
        and "函数“#impl:JsonDecodeError::to_json”" in first_message
        and "无法把“数组[元组[枚举#4,文本]]”转换为“数组[原始指针]”" in first_message,
        "core/debug 源码阻塞定位",
        f"期望 SI1002 且首条为 core/json/from_json.mbt 的 JsonDecodeError::to_json "
        f"数组[元组]→数组[原始指针] 诊断；实际退出码={completed.returncode} "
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
