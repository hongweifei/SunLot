#!/usr/bin/env python3
"""生态标准库源码与真实原语对照套件。"""

from __future__ import annotations

import shutil
from pathlib import Path

from 辅助 import (
    Reporter,
    WorkDir,
    build_project,
    decode,
    detail_of,
    moon_executable,
    install_vendored_packages,
    moon_home,
    resolve_sun,
    run_cmd,
    write_executable_project,
)

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[2]
FIXTURES = HERE / "用例"

CASES = [
    ("标准数组", "标准数组", "3\n5\n7\n9\n4\n5\n1\n4\n4\n1\n3\n6\n", True),
    ("标准内建", "标准内建", "真\n-1\n", False),
    (
        "标准文本",
        "标准文本",
        "a,b,c\n3\na\nc\nxy\nbody\nbody\nnone\nheLlo\nheLLo\nbcd\n1\n2\n-1\n42\n255\n1000\n-7\n-8\n1\n0\n3\n100\n-1\n9223372036854775807\n4294967295\n99\n1\n1\n",
        True,
    ),
]


def _moonc_compare(reporter: Reporter, work: Path, label: str, source: Path) -> None:
    moon = moon_executable()
    project = work / f"moonc_{label}"
    if project.exists():
        shutil.rmtree(project)
    (project / "src").mkdir(parents=True)
    (project / "moon.mod").write_text(
        'name = "stdlib-compare"\nversion = "0.1.0"\n', encoding="utf-8"
    )
    imports = []
    if label == "标准数组":
        imports.append('  "moonbitlang/core/array",')
    if label == "标准文本":
        imports.append('  "moonbitlang/core/string",')
    (project / "src" / "moon.pkg").write_text(
        'options("is-main": true)\n\nimport {\n' + "\n".join(imports) + "\n}\n",
        encoding="utf-8",
    )
    shutil.copyfile(source, project / "src" / "main.mbt")
    completed = run_cmd(
        [moon, "run", "src", "--target", "native"],
        cwd=project,
        timeout=300,
        env={"MOON_HOME": str(moon_home())},
    )
    if completed.returncode != 0:
        reporter.fail(f"{label} moonc 对照", f"moonc 执行失败：{detail_of(completed)}")
        return
    reporter.ok(f"{label} moonc 执行")


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("生态标准库")
    printed: dict[str, str] = {}
    with WorkDir("eco-stdlib") as work:
        for name, fixture, expected, compare in CASES:
            source = FIXTURES / fixture / "main.mbt"
            project = write_executable_project(
                work / f"case_{name}",
                f"标准{name}",
                source=source.read_text(encoding="utf-8"),
                imports={
                    "moonbitlang/core/string": "string",
                    "moonbitlang/core/array": "array",
                    "moonbitlang/core/builtin": "builtin",
                },
                source_name="main.mbt",
                description=None,
            )
            compiled, artifacts = build_project(sun, project, "windows-x86_64")
            if compiled.returncode != 0 or not artifacts:
                reporter.fail(f"{name} 构建", f"期望生成产物；实际 {detail_of(compiled)}")
                continue
            reporter.ok(f"{name} 构建")
            ran = run_cmd([artifacts[0]], timeout=60)
            out = decode(ran.stdout).replace("\r\n", "\n")
            reporter.check(
                ran.returncode == 0 and out == expected,
                f"{name} 运行",
                f"期望={expected!r}；实际={out!r} 退出码={ran.returncode}",
            )
            printed[name] = out
            if compare:
                moon_project = work / f"moonc_{name}"
                if moon_project.exists():
                    shutil.rmtree(moon_project)
                (moon_project / "src").mkdir(parents=True)
                (moon_project / "moon.mod").write_text(
                    'name = "stdlib-compare"\nversion = "0.1.0"\n', encoding="utf-8"
                )
                import_line = (
                    '"moonbitlang/core/array"' if name == "标准数组"
                    else '"moonbitlang/core/string"'
                )
                if name == "标准内建":
                    import_line = '"moonbitlang/core/builtin"'
                (moon_project / "src" / "moon.pkg").write_text(
                    'options("is-main": true)\n\nimport {\n  ' + import_line + ',\n}\n',
                    encoding="utf-8",
                )
                shutil.copyfile(source, moon_project / "src" / "main.mbt")
                moon_ran = run_cmd(
                    [moon_executable(), "run", "src", "--target", "native"],
                    cwd=moon_project,
                    timeout=300,
                    env={"MOON_HOME": str(moon_home())},
                )
                if moon_ran.returncode != 0:
                    reporter.fail(f"{name} moonc 对照", f"moonc 失败：{detail_of(moon_ran)}")
                else:
                    moon_out = decode(moon_ran.stdout).replace("\r\n", "\n")
                    reporter.check(
                        moon_out == out,
                        f"{name} moonc 对照",
                        f"moonc={moon_out!r}；sun={out!r}",
                    )
        exported = FIXTURES / "再导出"
        project = write_executable_project(
            work / "case_再导出",
            "再导出",
            source=(exported / "main.mbt").read_text(encoding="utf-8"),
            imports={},
            source_name="main.mbt",
            description=None,
        )
        shutil.copyfile(exported / "sun.pkg", project / "src" / "sun.pkg")
        install_vendored_packages(project, exported / "third_party")
        compiled, artifacts = build_project(sun, project, "windows-x86_64")
        if compiled.returncode == 0 and artifacts:
            reporter.ok("再导出 构建")
            ran = run_cmd([artifacts[0]], timeout=60)
            out = decode(ran.stdout).replace("\r\n", "\n")
            reporter.check(
                ran.returncode == 0 and out == "14\n5\n",
                "再导出 运行",
                f"实际={out!r} 退出码={ran.returncode}",
            )
        else:
            reporter.fail("再导出 构建", detail_of(compiled)
        )
        # 结构检查：包成员运行库映射表已删除，仅保留编译器内建原语集合。
        lowering = (REPO_ROOT / "src" / "编译器" / "降级" / "降级包与链接调用.mbt").read_text(
            encoding="utf-8"
        )
        reporter.check(
            "core_package_runtime_function" not in lowering
            and "生态包使用运行库映射" not in lowering,
            "映射表已删除",
            "期望降级包与链接调用中不存在包成员运行库映射表",
        )
        reporter.check(
            "moonbitlang/core/fixedarray" not in lowering
            and "moonbitlang/core/arrayview" not in lowering,
            "不存在的包已移出内建集合",
            "期望内建原语集合不再列出 core 中不存在的 fixedarray/arrayview 包",
        )
        sun_fixture = FIXTURES / "中文调用" / "main.sun"
        project = write_executable_project(
            work / "case_中文调用",
            "中文调用",
            source=sun_fixture.read_text(encoding="utf-8"),
            imports={"moonbitlang/core/builtin": "builtin"},
            source_name="main.sun",
            description=None,
        )
        compiled, artifacts = build_project(sun, project, "windows-x86_64")
        if compiled.returncode == 0 and artifacts:
            reporter.ok("中文调用 构建")
            ran = run_cmd([artifacts[0]], timeout=60)
            out = decode(ran.stdout).replace("\r\n", "\n")
            reporter.check(ran.returncode == 0 and out == "甲乙丙丁\n", "中文调用 运行", f"实际={out!r}")
        else:
            reporter.fail("中文调用 构建", detail_of(compiled))
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
