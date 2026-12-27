"""测试框架自检：套件发现、结果契约与共享辅助。"""

from __future__ import annotations

import contextlib
import importlib
import io
import os
import subprocess
from pathlib import Path

from 辅助 import (
    Reporter,
    WorkDir,
    detail_of,
    emit_result,
    make_project,
    module_manifest,
    package_manifest,
    parse_result,
    write_executable_project,
    write_file,
    write_library_project,
    wsl_path,
)


def _test_discovery(reporter: Reporter, work: Path) -> None:
    runner = importlib.import_module("run")
    suites = runner.discover_suites()
    expected = {
        "根检查",
        "根测试",
        "基准",
        "驱动",
        "运行库",
        "平台",
        "优化流程",
        "内建原语集成",
        "交叉验证",
        "生态",
        "双语法",
        "内建原语",
        "优化",
        "格式结构",
        "自检",
    }
    missing = sorted(expected - set(suites))
    reporter.check(not missing, "发现全部既有套件", f"缺少={missing}")
    reporter.check(
        suites["驱动"].kind == "集成"
        and suites["驱动"].target == "集成.驱动.套件"
        and suites["双语法"].kind == "单元"
        and suites["双语法"].target == "单元/双语法",
        "套件名称与目录约定一致",
        (
            f"驱动={suites['驱动']} 双语法={suites['双语法']}"
        ),
    )

    root = work / "发现根"
    (root / "集成" / "甲套件").mkdir(parents=True)
    write_file(root / "集成" / "甲套件" / "套件.py", "")
    (root / "集成" / "无套件").mkdir(parents=True)
    (root / "单元" / "乙套件").mkdir(parents=True)
    write_file(root / "单元" / "乙套件" / "moon.pkg", "")
    (root / "单元" / "无清单").mkdir(parents=True)
    integration = runner.discover_integration(root / "集成")
    unit = runner.discover_unit(root / "单元")
    reporter.check(
        integration == {"甲套件": "集成.甲套件.套件"},
        "集成套件按套件.py发现",
        f"实际={integration}",
    )
    reporter.check(
        unit == {"乙套件": "单元/乙套件"},
        "单元套件按moon.pkg发现",
        f"实际={unit}",
    )

    duplicate = work / "重复根"
    (duplicate / "集成" / "同名").mkdir(parents=True)
    write_file(duplicate / "集成" / "同名" / "套件.py", "")
    (duplicate / "单元" / "同名").mkdir(parents=True)
    write_file(duplicate / "单元" / "同名" / "moon.pkg", "")
    raised = False
    try:
        runner.discover_suites(duplicate / "集成", duplicate / "单元")
    except RuntimeError:
        raised = True
    reporter.check(raised, "集成与单元同名套件被拒绝", "期望抛出 RuntimeError")


def _test_results(reporter: Reporter) -> None:
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        emit_result("示例", 4, 1)
    reporter.check(
        parse_result(buffer.getvalue()) == (4, 1),
        "结构化结果行可往返解析",
        f"实际={buffer.getvalue()!r}",
    )
    reporter.check(
        parse_result("前文\n共 5 项，通过 3，失败 2\n") == (3, 2),
        "兼容中文汇总解析",
    )
    reporter.check(
        parse_result("Total tests: 9, passed: 8, failed: 1\n") == (8, 1),
        "兼容 MoonBit 测试汇总解析",
    )
    reporter.check(
        parse_result("没有汇总行") is None,
        "缺失汇总时返回空",
    )

    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        reporter_ = Reporter("汇总")
        reporter_.ok("甲")
        reporter_.fail("乙", "丙")
        code = reporter_.finish()
    reporter.check(
        code == 1 and parse_result(buffer.getvalue()) == (1, 1),
        "Reporter 输出结构化汇总",
        f"退出码={code} 输出={buffer.getvalue()!r}",
    )


def _test_helpers(reporter: Reporter, work: Path) -> None:
    module = module_manifest("模块甲")
    plain = module_manifest(
        "模块乙",
        description=None,
        extra='[依赖.丙]\n路径 = "../丙"\n',
    )
    reporter.check(
        '名称 = "模块甲"' in module
        and '描述 = "工程管理测试模块"' in module
        and '描述 =' not in plain
        and "[依赖.丙]" in plain,
        "模块清单构造与可选描述",
        f"默认={module!r} 无描述={plain!r}",
    )
    package = package_manifest("可执行", imports={"b": "y", "a": "x"})
    reporter.check(
        '类型 = "可执行"' in package
        and package.index('"a"') < package.index('"b"')
        and '"a" = "x"' in package,
        "包清单导入按键排序",
        f"实际={package!r}",
    )

    source = work / "源.sun"
    write_file(source, "#语言 中文\n输出“自检”。\n")
    project = make_project(
        work / "最小工程",
        source,
        include_env=True,
        package_name="最小",
    )
    mod_text = (project / "sun.mod").read_text(encoding="utf-8")
    pkg_text = (project / "src" / "sun.pkg").read_text(encoding="utf-8")
    reporter.check(
        '名称 = "最小"' in mod_text
        and "描述 =" not in mod_text
        and '"moonbitlang/core/env" = "env"' in pkg_text
        and (project / "src" / "main.sun").is_file(),
        "make_project 生成最小工程",
        f"mod={mod_text!r} pkg={pkg_text!r}",
    )

    executable = write_executable_project(
        work / "可执行工程",
        "可执行",
        imports={"甲": "甲"},
        source="fn main {}\n",
        source_name="main.mbt",
        description=None,
    )
    library = write_library_project(work / "库工程", "库")
    reporter.check(
        (executable / "src" / "main.mbt").is_file()
        and '"甲" = "甲"' in (executable / "src" / "sun.pkg").read_text(encoding="utf-8")
        and (library / "src" / "lib.sun").is_file()
        and '类型 = "库"' in (library / "src" / "sun.pkg").read_text(encoding="utf-8"),
        "可执行与库工程测试样例构造",
        f"可执行={executable} 库={library}",
    )

    completed = subprocess.CompletedProcess(
        args=[],
        returncode=1,
        stdout=b"",
        stderr=b'{"severity":"error","code":"SE2001"}\n',
    )
    detail = detail_of(completed)
    reporter.check(
        "退出码=1" in detail and "SE2001" in detail,
        "失败详情包含退出码与诊断",
        f"实际={detail!r}",
    )

    if os.name == "nt":
        reporter.check(
            wsl_path(Path("C:/Projects/SunLot/测试")) == "/mnt/c/Projects/SunLot/测试",
            "WSL 路径转换",
            f"实际={wsl_path(Path('C:/Projects/SunLot/测试'))!r}",
        )


def run(reporter: Reporter, work: Path) -> None:
    _test_discovery(reporter, work)
    _test_results(reporter)
    _test_helpers(reporter, work)


def main() -> int:
    reporter = Reporter("测试框架自检")
    with WorkDir("selftest") as work:
        run(reporter, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
