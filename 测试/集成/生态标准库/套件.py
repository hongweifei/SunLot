#!/usr/bin/env python3
"""生态标准库源码与真实原语对照套件。"""

from __future__ import annotations

import re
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
    isolated_moon_env,
    moon_executable,
    install_vendored_packages,
    resolve_sun,
    run_cmd,
    write_executable_project,
)

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[2]
FIXTURES = HERE / "用例"

CASES = [
    ("标准数组", "标准数组", "3\n5\n7\n9\n4\n5\n1\n4\n4\n1\n3\n6\n", True),
    ("标准内建", "标准内建", "true\n-1\n", False),
    ("默认值", "默认值", "0\n0\n0\n0\n", True),
    ("标准字节", "标准字节", "3\n65\n2\n67\n", True),
    (
        "标准文本",
        "标准文本",
        "a,b,c\n3\na\nc\nxy\nbody\nbody\nnone\nheLlo\nheLLo\nbcd\n1\n2\n-1\n42\n255\n1000\n-7\n-8\n1\n0\n3\n100\n-1\n9223372036854775807\n4294967295\n99\n1\n1\n",
        True,
    ),
    (
        "核心单精度浮点",
        "核心单精度浮点",
        "3\n7\n7\n12\n0.75\n-1\n3\n3\n5\n6\n",
        True,
    ),
    (
        "核心双精度",
        "核心双精度",
        "4\n4\n3\n3\n-3\n1\n1\n1\n1\n1\n42\n4\n8\n1\n-2\n1\n4\n",
        True,
    ),
    (
        "核心十六位",
        "核心十六位",
        "32767\n-32768\n10\n4\n21\n2\n1\n7\n7\n3\n7\n4\n28\n3\n-8\n1\n0\n-1\n0\n13\n3\n7\n3\n3\n7\n7\n7\n1\n1\n0\n1\n",
        True,
    ),
    ("核心选项", "核心选项", "7\n-1\n9\n100\n-1\n11\n-1\n", True),
    ("核心字节", "核心字节", "255\n0\n127\n1\n1\n1\n255\n0\n", True),
    ("核心循环", "核心循环", "20\n7\n2\n", True),
    (
        "核心队列",
        "核心队列",
        "3\n1\n1\n3\n2\n0\n3\n6\n1\n",
        True,
        "main.mbt",
    ),
    (
        "核心队列中文",
        "核心队列",
        "3\n1\n1\n3\n2\n0\n3\n6\n1\n",
        True,
        "main.sun",
    ),
    (
        "核心双端队列",
        "核心双端队列",
        "4\n1\n4\n1\n4\n2\n9\n1\n4\n2\n2\n9\n1\n",
        True,
        "main.mbt",
    ),
    (
        "核心双端队列中文",
        "核心双端队列",
        "4\n1\n4\n1\n4\n2\n9\n1\n4\n2\n2\n9\n1\n",
        True,
        "main.sun",
    ),
    (
        "核心列表",
        "核心列表",
        "3\n3\n4\n6\n1\n2\n3\n18\n1\n6\n",
        True,
        "main.mbt",
    ),
    (
        "核心列表中文",
        "核心列表",
        "3\n3\n4\n6\n1\n2\n3\n18\n1\n6\n",
        True,
        "main.sun",
    ),
    (
        "核心延迟",
        "核心延迟",
        "42\n42\n7\n42\n-1\n9\n",
        True,
        "main.mbt",
    ),
    (
        "核心延迟中文",
        "核心延迟",
        "42\n42\n7\n42\n-1\n9\n",
        True,
        "main.sun",
    ),
    (
        "核心引用",
        "核心引用",
        "42\n7\n9\n7\n",
        True,
        "main.mbt",
    ),
    (
        "核心引用中文",
        "核心引用",
        "42\n7\n9\n7\n",
        True,
        "main.sun",
    ),
    (
        "核心哈希映射",
        "核心哈希映射",
        "2\n2\n3\n6\n1\n0\n2\n-1\n",
        True,
        "main.mbt",
    ),
    (
        "核心哈希映射中文",
        "核心哈希映射",
        "2\n2\n3\n6\n1\n0\n2\n-1\n",
        True,
        "main.sun",
    ),
    (
        "核心有序映射",
        "核心有序映射",
        "2\n4\n1\n0\n3\n6\n2\n-1\n",
        True,
        "main.mbt",
    ),
    (
        "核心有序映射中文",
        "核心有序映射",
        "2\n4\n1\n0\n3\n6\n2\n-1\n",
        True,
        "main.sun",
    ),
    (
        "核心范围",
        "核心范围",
        "0\n1\n2\n4\n0\n9\n4\n10\n1\n6\n5\n0\n7\n8\n-1\n",
        True,
        "main.mbt",
    ),
    (
        "核心范围中文",
        "核心范围",
        "0\n1\n2\n4\n0\n9\n4\n10\n1\n6\n5\n0\n7\n8\n-1\n",
        True,
        "main.sun",
    ),
    ("核心元组", "核心元组", "0\n0\n0\n0\n0\n0\n0\n0\n0\n0\n0\n0\n0\n", True),
    (
        "核心范围步进",
        "核心范围步进",
        "3\n5\n3\n4\n4\n0.5\n3\n1\n",
        True,
    ),
    ("类型限定构造", "类型限定构造", "3\n1\n", True),
    ("空载荷报错构造子", "空载荷报错构造子", "1\n", True),
    ("错误捕获消费", "错误捕获消费", "1\n7\n", True),
    ("多分支无错回调", "多分支无错回调", "7\n99\n", True),
    ("别名前向引用", "别名前向引用", "7\n", True),
    ("局部函数返回推断", "局部函数返回推断", "2\n", True),
    ("枚举剩余构造子模式", "枚举剩余构造子模式", "0\n1\n", True),
    ("元组数字成员", "元组数字成员", "7\n文本\n2\n6\n5\n", True),
    ("下标别名记录字面量", "下标别名记录字面量", "1\n1\n", True),
    ("大整数字面量定向", "大整数字面量定向", "3\n1\n", True),
    ("错误类型约束", "错误类型约束", "1\n", True),
    (
        "位串模式",
        "位串模式",
        "4\n1\n19\n513\n1027\n134678021\n202050057\n8\n578437695752307201\n1157159078456920585\n",
        True,
    ),
    (
        "核心编码",
        "核心编码",
        "héllo\n5\n6\nhéllo\n3\n3\n",
        True,
    ),
    (
        "特质对象转换",
        "特质对象转换",
        "42\nhi\n7\n9\n1\n1\n",
        True,
    ),
    # 以下用例的期望输出由 `moonc` 实跑同一份 `main.mbt` 得到，保存在用例目录的
    # `expected.txt` 中（`_run_case` 优先读取该文件）。
    ("核心数组映射", "核心数组映射", "5\n5\n1\n0\n2\n9\n2\n1\n1\n3\n2\n", True),
    ("核心整数", "核心整数", "2147483647\n-2147483648\n42\n7\n", True),
    ("核心比较函数", "核心比较函数", "7\n3\n2\n5\n", True),
    ("核心无符号整数", "核心无符号整数", "4294967295\n0\n0\n", True),
    (
        "核心浮点扩展",
        "核心浮点扩展",
        "4\n1024\n4\n-1\n1.5\n2.5\n1\n1\n1.5\n-1\n-2.5\n2.5\n7\n1\n1\n1\n1\n",
        True,
    ),
]


def _fixture_imports(fixture_dir: Path, default: dict[str, str]) -> dict[str, str]:
    manifest = fixture_dir / "sun.pkg"
    if not manifest.is_file():
        return default
    imports: dict[str, str] = {}
    for line in manifest.read_text(encoding="utf-8").splitlines():
        match = re.match(r'\s*"([^"]+)"\s*=\s*"([^"]+)"', line)
        if match:
            imports[match.group(1)] = match.group(2)
    return imports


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
        env=isolated_moon_env(),
    )
    if completed.returncode != 0:
        reporter.fail(f"{label} moonc 对照", f"moonc 执行失败：{detail_of(completed)}")
        return
    reporter.ok(f"{label} moonc 执行")


def _run_case(
    reporter,
    *,
    sun: Path,
    work: Path,
    name: str,
    fixture: str,
    expected: str,
    compare: bool,
    source_name: str = "main.mbt",
) -> None:
    fixture_dir = FIXTURES / fixture
    # `expected.txt` 存在时以它为准（新用例的期望输出由 moonc 实跑生成）。
    expected_file = fixture_dir / "expected.txt"
    if expected_file.is_file():
        expected = decode(expected_file.read_bytes()).replace("\r\n", "\n")
    source = fixture_dir / source_name
    imports = _fixture_imports(
        fixture_dir,
        {
            "moonbitlang/core/string": "string",
            "moonbitlang/core/array": "array",
            "moonbitlang/core/builtin": "builtin",
        },
    )
    project = write_executable_project(
        work / f"case_{name}",
        f"标准{name}",
        source=source.read_text(encoding="utf-8"),
        imports=imports,
        source_name=source_name,
        description=None,
    )
    helper = fixture_dir / "helper.mbt"
    if source_name == "main.sun" and helper.is_file():
        shutil.copyfile(helper, project / "src" / "helper.mbt")
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(f"{name} 构建", f"期望生成产物；实际 {detail_of(compiled)}")
        return
    reporter.ok(f"{name} 构建")
    ran = run_cmd([artifacts[0]], timeout=60)
    out = decode(ran.stdout).replace("\r\n", "\n")
    reporter.check(
        ran.returncode == 0 and out == expected,
        f"{name} 运行",
        f"期望={expected!r}；实际={out!r} 退出码={ran.returncode}",
    )
    if compare:
        moon_project = work / f"moonc_{name}"
        if moon_project.exists():
            shutil.rmtree(moon_project)
        (moon_project / "src").mkdir(parents=True)
        (moon_project / "moon.mod").write_text(
            'name = "stdlib-compare"\nversion = "0.1.0"\n', encoding="utf-8"
        )
        if (fixture_dir / "sun.pkg").is_file():
            import_lines = "\n".join(
                f'  "{package}",' for package in imports
            )
        else:
            import_line = (
                '"moonbitlang/core/array"' if name == "标准数组"
                else '"moonbitlang/core/string"'
            )
            if name == "标准内建":
                import_line = '"moonbitlang/core/builtin"'
            import_lines = "  " + import_line + ","
        (moon_project / "src" / "moon.pkg").write_text(
            'options("is-main": true)\n\nimport {\n' + import_lines + '\n}\n',
            encoding="utf-8",
        )
        shutil.copyfile(fixture_dir / "main.mbt", moon_project / "src" / "main.mbt")
        moon_ran = run_cmd(
            [moon_executable(), "run", "src", "--target", "native"],
            cwd=moon_project,
            timeout=300,
            env=isolated_moon_env(),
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


def _run_support(reporter, *, sun: Path, work: Path) -> None:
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
        reporter.fail("再导出 构建", detail_of(compiled))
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
        "期望内建原语集合只包含 core 中实际存在的包",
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


def _run_chinese_core(reporter, *, sun: Path, work: Path) -> None:
    fixture = FIXTURES / "中文核心调用"
    imports = _fixture_imports(
        fixture,
        {
            "moonbitlang/core/double": "double",
            "moonbitlang/core/int16": "int16",
            "moonbitlang/core/option": "option",
            "moonbitlang/core/byte": "byte",
        },
    )
    project = write_executable_project(
        work / "case_中文核心调用",
        "中文核心调用",
        source=(fixture / "main.sun").read_text(encoding="utf-8"),
        imports=imports,
        source_name="main.sun",
        description=None,
    )
    shutil.copyfile(fixture / "helper.mbt", project / "src" / "helper.mbt")
    compiled, artifacts = build_project(sun, project, "windows-x86_64")
    if compiled.returncode == 0 and artifacts:
        reporter.ok("中文核心调用 构建")
        ran = run_cmd([artifacts[0]], timeout=60)
        out = decode(ran.stdout).replace("\r\n", "\n")
        reporter.check(
            ran.returncode == 0 and out == "4\n4\n10\n32767\n9\n255\n",
            "中文核心调用 运行",
            f"实际={out!r} 退出码={ran.returncode}",
        )
    else:
        reporter.fail("中文核心调用 构建", detail_of(compiled))


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("生态标准库")
    with WorkDir("eco-stdlib") as work:
        tasks = [
            partial(
                _run_case,
                sun=sun,
                work=work,
                name=name,
                fixture=fixture,
                expected=expected,
                compare=compare,
                source_name=source_name,
            )
            for name, fixture, expected, compare, *rest in CASES
            for source_name in [rest[0] if rest else "main.mbt"]
        ]
        tasks.append(partial(_run_support, sun=sun, work=work))
        tasks.append(partial(_run_chinese_core, sun=sun, work=work))
        并发执行(reporter, tasks)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
