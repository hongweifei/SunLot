"""中间表示文本转储端到端用例：阶段、过滤、文件输出与命令限制。"""

from __future__ import annotations

from pathlib import Path

from 辅助 import (
    Reporter,
    decode,
    detail_of,
    make_project,
    parse_diagnostics,
    run_cmd,
)

FIXTURES = Path(__file__).resolve().parent / "用例"


def _text(completed) -> str:
    return decode(completed.stdout).replace("\r\n", "\n")


def _section_body(text: str) -> str:
    parts = text.split("\n", 2)
    return parts[2] if len(parts) == 3 else ""


def _sun_build(
    sun: Path,
    project: Path,
    *extra: str,
    profile: str = "debug",
):
    return run_cmd(
        [
            sun,
            "build",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            profile,
            *extra,
        ],
        cwd=project,
        timeout=240,
    )


def _sun_check(sun: Path, project: Path, *extra: str):
    return run_cmd(
        [
            sun,
            "check",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
            *extra,
        ],
        cwd=project,
        timeout=240,
    )


def test_ir_dump(reporter: Reporter, sun: Path, work: Path) -> None:
    project = make_project(
        work / "IR转储工程",
        FIXTURES / "IR转储" / "主程序.mbt",
        package_name="IR转储工程",
    )

    lowered = _sun_build(sun, project, "--dump-ir", "lowered")
    lowered_out = _text(lowered)
    lowered_diags = parse_diagnostics(lowered)
    reporter.check(
        lowered.returncode == 0
        and not lowered_diags
        and decode(lowered.stderr) == ""
        and "######## 模块 IR转储工程 ########\n" in lowered_out
        and "==== IR 阶段：lowered：包 IR转储工程 ====\n" in lowered_out
        and "模块 IR转储工程{\n" in lowered_out
        and "函数 求和(" in lowered_out
        and "函数 计算(" in lowered_out
        and "函数 main(" in lowered_out
        and "指令#3 整数乘" in lowered_out,
        "IR 转储 lowered 覆盖用户包与函数",
        detail_of(lowered),
    )

    filtered = _sun_build(
        sun,
        project,
        "--dump-ir",
        "lowered",
        "--dump-ir-function",
        "计算",
    )
    filtered_out = _text(filtered)
    symbol_filtered = _sun_build(
        sun,
        project,
        "--dump-ir",
        "lowered",
        "--dump-ir-function",
        "sunlot_计算",
    )
    reporter.check(
        filtered.returncode == 0
        and symbol_filtered.returncode == 0
        and _text(symbol_filtered) == filtered_out
        and "==== IR 阶段：lowered：包 IR转储工程 ====\n" in filtered_out
        and "模块 IR转储工程{\n" in filtered_out
        and "函数 计算(" in filtered_out
        and "函数 求和(" not in filtered_out
        and "函数 main(" not in filtered_out
        and "  源文件=" not in filtered_out
        and "  导出[" not in filtered_out
        and "  类型#" not in filtered_out
        and "  全局#" not in filtered_out
        and "  常量#" not in filtered_out
        and "  外部#" not in filtered_out,
        "IR 转储函数过滤仅输出匹配函数与最小模块头",
        f"filtered={detail_of(filtered)} symbol={detail_of(symbol_filtered)}",
    )

    linked = _sun_build(
        sun,
        project,
        "--dump-ir",
        "linked",
        "--dump-ir-function",
        "计算",
        profile="release",
    )
    optimized_calc = _sun_build(
        sun,
        project,
        "--dump-ir",
        "optimized",
        "--dump-ir-function",
        "计算",
        profile="release",
    )
    final_calc = _sun_build(
        sun,
        project,
        "--dump-ir",
        "final",
        "--dump-ir-function",
        "计算",
        profile="release",
    )
    optimized_entry = _sun_build(
        sun,
        project,
        "--dump-ir",
        "optimized",
        "--dump-ir-function",
        "程序入口",
        profile="release",
    )
    final_entry = _sun_build(
        sun,
        project,
        "--dump-ir",
        "final",
        "--dump-ir-function",
        "程序入口",
        profile="release",
    )
    linked_out = _text(linked)
    optimized_calc_out = _text(optimized_calc)
    final_calc_out = _text(final_calc)
    optimized_entry_out = _text(optimized_entry)
    final_entry_out = _text(final_entry)
    reporter.check(
        linked.returncode == 0
        and optimized_calc.returncode == 0
        and final_calc.returncode == 0
        and optimized_entry.returncode == 0
        and final_entry.returncode == 0
        and "整数乘" in linked_out
        and "立即2" in linked_out
        and "立即3" in linked_out
        and "立即4" in linked_out
        and "立即14" not in linked_out
        and "函数 计算(" not in optimized_calc_out
        and "==== IR 阶段：optimized：模块 IR转储工程 ====\n" in optimized_calc_out
        and "（未找到函数：计算）\n" in optimized_calc_out
        and "==== IR 阶段：final：模块 IR转储工程 ====\n" in final_calc_out
        and "（未找到函数：计算）\n" in final_calc_out
        and "函数 程序入口(" in optimized_entry_out
        and "立即17" in optimized_entry_out
        and "整数乘" not in optimized_entry_out
        and "函数 程序入口(" in final_entry_out
        and "立即17" in final_entry_out
        and "整数乘" not in final_entry_out
        and _section_body(final_entry_out) == _section_body(optimized_entry_out),
        "IR 转储 release linked 与 optimized/final 展示折叠与内联差异",
        (
            f"linked={detail_of(linked)} calc_opt={detail_of(optimized_calc)} "
            f"calc_final={detail_of(final_calc)} "
            f"entry_opt={detail_of(optimized_entry)} "
            f"entry_final={detail_of(final_entry)}"
        ),
    )

    missing = _sun_build(
        sun,
        project,
        "--dump-ir",
        "optimized",
        "--dump-ir-function",
        "不存在的函数",
        profile="release",
    )
    missing_out = _text(missing)
    reporter.check(
        missing.returncode == 0
        and "==== IR 阶段：optimized：模块 IR转储工程 ====\n" in missing_out
        and "（未找到函数：不存在的函数）\n" in missing_out
        and "模块 运行时{" not in missing_out,
        "IR 转储过滤未找到函数输出阶段头与确定提示",
        detail_of(missing),
    )

    ir_path = project / "ir-output.txt"
    ir_out_result = _sun_build(
        sun,
        project,
        "--dump-ir",
        "lowered",
        "--dump-ir-function",
        "计算",
        "--ir-out",
        str(ir_path),
    )
    reporter.check(
        ir_out_result.returncode == 0
        and decode(ir_out_result.stdout) == ""
        and decode(ir_out_result.stderr) == ""
        and ir_path.is_file()
        and ir_path.read_text(encoding="utf-8") == filtered_out,
        "IR 转储 --ir-out 写文件且标准输出为空",
        (
            f"{detail_of(ir_out_result)} 文件存在={ir_path.is_file()} "
            f"内容={(ir_path.read_text(encoding='utf-8')[:200] if ir_path.is_file() else '')!r}"
        ),
    )

    missing_ir_path = project / "ir-missing.txt"
    missing_ir_result = _sun_build(
        sun,
        project,
        "--dump-ir",
        "optimized",
        "--dump-ir-function",
        "计算",
        "--ir-out",
        str(missing_ir_path),
        profile="release",
    )
    reporter.check(
        missing_ir_result.returncode == 0
        and decode(missing_ir_result.stdout) == ""
        and decode(missing_ir_result.stderr) == ""
        and missing_ir_path.is_file()
        and missing_ir_path.read_text(encoding="utf-8") == optimized_calc_out,
        "IR 转储 --ir-out 写出未找到阶段提示",
        (
            f"{detail_of(missing_ir_result)} 文件存在={missing_ir_path.is_file()} "
            f"内容={(missing_ir_path.read_text(encoding='utf-8')[:200] if missing_ir_path.is_file() else '')!r}"
        ),
    )

    checked = _sun_check(sun, project, "--dump-ir", "lowered")
    checked_out = _text(checked)
    checked_build = _sun_build(sun, project, "--check", "--dump-ir", "lowered")
    reporter.check(
        checked.returncode == 0
        and not parse_diagnostics(checked)
        and checked_out == lowered_out
        and checked_build.returncode == 0
        and _text(checked_build) == checked_out,
        "IR 转储 check 与 build --check 走同一降级路径",
        f"check={detail_of(checked)} build={detail_of(checked_build)}",
    )

    all_stages = _sun_build(
        sun,
        project,
        "--dump-ir",
        "all",
        "--dump-ir-function",
        "计算",
        profile="release",
    )
    all_out = _text(all_stages)
    stage_headers = [
        "==== IR 阶段：lowered：包 IR转储工程 ====\n",
        "==== IR 阶段：merged：模块 IR转储工程 ====\n",
        "==== IR 阶段：linked：模块 IR转储工程 ====\n",
        "==== IR 阶段：optimized：模块 IR转储工程 ====\n",
        "==== IR 阶段：final：模块 IR转储工程 ====\n",
    ]
    positions = [all_out.find(header) for header in stage_headers]
    all_repeat = _sun_build(
        sun,
        project,
        "--dump-ir",
        "all",
        "--dump-ir-function",
        "计算",
        profile="release",
    )
    reporter.check(
        all_stages.returncode == 0
        and all(pos >= 0 for pos in positions)
        and positions == sorted(positions)
        and "函数 计算(" in all_out
        and all_out.count("函数 计算(") == 3
        and "函数 求和(" not in all_out
        and "函数 平台_" not in all_out
        and "==== IR 阶段：optimized：模块 IR转储工程 ====\n（未找到函数：计算）\n" in all_out
        and "==== IR 阶段：final：模块 IR转储工程 ====\n（未找到函数：计算）\n" in all_out
        and _text(all_repeat) == all_out,
        "IR 转储 all 阶段区段有序且重复输出确定",
        detail_of(all_stages),
    )

    rejected = [
        (["run", "--dump-ir", "lowered"], "run"),
        (["test", "--dump-ir-function", "计算"], "test"),
        (["fmt", "--ir-out", "ir.txt"], "fmt"),
        (["build", "--dump-ir", "invalid"], "invalid"),
        (["build", "--dump-ir", ""], "empty"),
    ]
    for args, label in rejected:
        completed = run_cmd([sun, *args], cwd=project, timeout=120)
        diags = parse_diagnostics(completed)
        codes = [str(item.get("code", "")) for item in diags]
        reporter.check(
            completed.returncode == 3
            and decode(completed.stdout) == ""
            and any(code.startswith("SJ") for code in codes),
            f"IR 转储选项拒绝：{label}",
            detail_of(completed),
        )
