#!/usr/bin/env python3
"""语言值系统套件：细化类型、前向返回推断与任意动态值。

覆盖：
- 编译时细化类型校验接受完整语句组谓词并在字面量绑定处求值；
- 编译时细化拒绝非法值、细化链逐层拒绝；
- 运行时细化类型声明、绑定校验与细化链运行时错误（R1001）；
- `是` 判定按校验谓词生效，`不是` 取反；
- 未标注返回类型的单级前向推断与无基准自环诊断；
- 省略参数类型按 `任意` 执行动态运算；
- `任意` 输出、非法动态运算 R1001、未标注表动态放宽与显式标注严格拒绝。
"""

from __future__ import annotations

import sys
from functools import partial
from pathlib import Path

from 辅助 import (  # noqa: E402
    Reporter,
    并发执行,
    WorkDir,
    build_project,
    decode,
    detail_of,
    make_project,
    resolve_sun,
    run_cmd,
    write_file,
)

HERE = Path(__file__).resolve().parent
CASES = HERE / "用例"

PLACEHOLDER = "#语言 中文\n输出“占位”。\n"

PRIME_PREDICATE = """素数基于整数，数在{mode}校验：
    如果数小于二：
        返回假。
    试（整数）为二，
    当试乘试小于等于数时：
        如果数除以试的余数等于零：
            返回假。
        试变为试加一。
    返回真。
"""

COMPILE_TIME_OK = PRIME_PREDICATE.format(mode="编译时") + "甲（素数）为十七。\n输出甲。\n"

COMPILE_TIME_FAIL = PRIME_PREDICATE.format(mode="编译时") + "乙（素数）为四。\n"

RUNTIME_OK = PRIME_PREDICATE.format(mode="运行时") + "甲（素数）为十七。\n输出甲。\n"

RUNTIME_VIOLATION = PRIME_PREDICATE.format(mode="运行时") + "乙（素数）为四。\n输出乙。\n"

COMPILE_TIME_CHAIN = """正数基于数值，值在编译时校验：
    返回值大于零。
含十基于正数，值在编译时校验：
    返回值小于十。
甲（含十）为十五。
"""

RUNTIME_CHAIN_OK = """偶基于整数，数在运行时校验：
    返回数除以二的余数等于零。
含四偶基于偶，数在运行时校验：
    返回数小于四。
甲（含四偶）为二。
输出甲。
"""

RUNTIME_CHAIN_VIOLATION = """偶基于整数，数在运行时校验：
    返回数除以二的余数等于零。
甲（偶）为三。
输出“不应到达”。
"""

IS_JUDGMENT = """偶数基于整数，数在运行时校验：
    返回数除以二的余数等于零。
四（整数）为四。
三（整数）为三。
如果四是偶数：
    输出“四是偶数”。
如果三不是偶数：
    输出“三不是偶数”。
"""

FORWARD_INFER = """平方函数接受甲（数值）：
    返回甲乘甲。
输出以五求平方。
"""

FORWARD_CHAIN = """甲步函数接受值（数值）：
    返回值的乙步。
乙步函数接受值（数值）：
    返回值的丙步。
丙步函数接受值（数值）：
    返回值加一。
输出以五求甲步。
"""

FORWARD_SEEDED = """甲步函数接受甲（整数）：
    返回甲的乙步。
乙步函数接受甲（整数）：
    返回五。
输出以三求甲步。
"""

MUTUAL_RECURSION = """偶判函数接受甲（整数）：
    如果甲等于零：
        返回真。
    下一（整数）为甲减一，
    返回下一的奇判。
奇判函数接受甲（整数）：
    如果甲等于零：
        返回假。
    下一（整数）为甲减一，
    返回下一的偶判。
结果（真伪）为四的偶判。
输出结果。
"""

CONFLICTING_RETURNS = """冲突函数接受甲（真伪）：
    如果甲：
        返回一。
    返回“文”。
输出以真求冲突。
"""

ANY_BOOLEAN = """甲（任意）为真。
输出甲。
如果甲：
    输出“真”。
"""

ANY_INDEX = """甲（任意）为表：七、八。
输出甲的第一项。
"""

ANY_INDEX_INVALID = """甲（任意）为三。
输出甲的第一项。
"""

ANY_RECORD_FIELD = """位置由横（数值）、纵（数值）组成。
甲（任意）为位置：横为三、纵为四。
输出甲的横。
输出甲的纵。
"""

ANY_TYPE_KEY = """学生由姓名（文本）组成。
甲（学生）为学生：姓名为“甲”。
乙（任意）为甲。
丙（任意）为三。
输出乙是学生。
输出丙是学生。
"""

ANY_LENGTH = """甲（任意）为表：一、二。
输出甲的长度。
"""
ANY_APPEND = """数列为表：一、二。
数列追加“文”。
甲（任意）为数列。
甲追加真。
输出甲。
"""

ANY_APPEND_INVALID = """甲（任意）为三。
甲追加五。
输出“不应到达”。
"""

ANY_ITEM_STORE = """甲（任意）为表：一、二。
甲的第二项变为五。
输出甲。
"""

ANY_ITEM_STORE_INVALID = """甲（任意）为“文”。
甲的第一项变为五。
输出“不应到达”。
"""

ANY_DYNAMIC_LENGTH_ERROR = """甲（任意）为三。
输出甲的长度。
"""

REFINED_CHAIN_RETURN = """正数基于整数，值在运行时校验：
    返回值大于零。
含九基于正数，值在运行时校验：
    返回值小于十。
取小函数接受值（整数），返回类型为含九：
    返回值减九。
输出以四求取小。
"""

REFINED_ASSIGN_RUNTIME = """正数基于整数，值在运行时校验：
    返回值大于零。
甲（正数）为三。
甲变为零减一。
输出“不应到达”。
"""

REFINED_ASSIGN_COMPILE = """正数基于整数，值在编译时校验：
    返回值大于零。
甲（正数）为三。
甲变为零减一。
"""

REFINED_PARAM_RUNTIME = """正数基于整数，值在运行时校验：
    返回值大于零。
取正函数接受值（正数），返回类型为整数：
    返回值加一。
输出以负三求取正。
"""

REFINED_PARAM_COMPILE = """正数基于整数，值在编译时校验：
    返回值大于零。
取正函数接受值（正数），返回类型为整数：
    返回值加一。
输出以负三求取正。
"""

REFINED_RETURN_RUNTIME = """正数基于整数，值在运行时校验：
    返回值大于零。
正化函数接受甲（整数），返回类型为正数：
    返回甲减四。
输出以三求正化。
"""

REFINED_CHAIN_INNER_NAME = """正数基于整数，值在运行时校验：
    返回值大于零。
含九基于正数，值在运行时校验：
    返回值小于十。
甲（含九）为八。
甲变为负三。
输出“不应到达”。
"""


OMITTED_PARAMS_DYNAMIC = """位置由横（数值）、纵（数值）组成。
取长函数接受甲：
    返回甲的长度。
取纵函数接受甲：
    返回甲的纵。
点值（位置）为位置：横为三、纵为四。
输出以点值求取纵。
数列（表（任意））为表：七、八。
输出以数列求取长。
"""

REFINED_CONSTANT = """固定 下界为三。
素数基于整数，数在编译时校验：
    返回数大于下界。
甲（素数）为四。
输出甲。
"""

REFINED_CONSTANT_FAIL = """固定 下界为五。
素数基于整数，数在编译时校验：
    返回数大于下界。
甲（素数）为四。
输出甲。
"""

PURE_STATEMENT_GROUP = """素数基于整数，数在编译时校验：
    如果数小于二：
        返回假。
    试（整数）为二，
    当试乘试小于等于数时：
        如果数除以试的余数等于零：
            返回假。
        试变为试加一。
    返回真。
甲（素数）为十七。
输出甲。
"""

SIDE_EFFECT_PREDICATE = """副作用型基于整数，数在编译时校验：
    输出数，
    返回真。
甲（副作用型）为三。
"""

CONTAINER_TYPE_TESTS = """甲（任意）为表：一。
乙（任意）为映射：［“甲”为一］。
输出甲是表。
输出甲是映射。
输出乙是映射。
输出甲不是映射。
"""

ANY_REFINED_TEST = """素数基于整数，数在运行时校验：
    如果数小于二：
        返回假。
    试（整数）为二，
    当试乘试小于等于数时：
        如果数除以试的余数等于零：
            返回假。
        试变为试加一。
    返回真。
甲（任意）为十七。
乙（任意）为四。
输出甲是素数。
输出乙是素数。
输出乙不是素数。
"""

RUNTIME_RECORD_REFINEMENT = """位置由横（数值）、纵（数值）组成。
正点基于位置，值在运行时校验：
    返回值的横大于零。
甲（正点）为位置：横为三、纵为四。
输出“通过”。
"""

RUNTIME_RECORD_VIOLATION = """位置由横（数值）、纵（数值）组成。
正点基于位置，值在运行时校验：
    返回值的横大于五。
甲（正点）为位置：横为三、纵为四。
输出“通过”。
"""

RUNTIME_TABLE_REFINEMENT = """首位一表基于表，值在运行时校验：
    返回一等于以值、一求项。
甲（首位一表）为表：一、二。
输出“通过”。
"""

RUNTIME_TABLE_VIOLATION = """首位二表基于表，值在运行时校验：
    返回二等于以值、一求项。
甲（首位二表）为表：一、二。
输出“通过”。
"""

RUNTIME_MAP_REFINEMENT = """成绩将文本映射到整数。
语文非空基于成绩，值在运行时校验：
    返回以值、“语文”求映射含键。
甲（语文非空）为成绩：［“语文”为九十］。
输出“通过”。
"""

RUNTIME_MAP_VIOLATION = """成绩将文本映射到整数。
含数学基于成绩，值在运行时校验：
    返回以值、“数学”求映射含键。
甲（含数学）为成绩：［“语文”为九十］。
输出“通过”。
"""

TEXT_REFINEMENT = """文章基于文本，正文在编译时校验：
    返回正文的长度大于二十。
甲（文章）为“雅言是一门用中文写程序的语言，讲究语序与标点。”。
输出甲。
"""

TEXT_REFINEMENT_FAIL = """文章基于文本，正文在编译时校验：
    返回正文的长度大于二十。
甲（文章）为“短”。
"""

REFINED_TABLE_LENGTH = """非空表基于表，值在运行时校验：
    返回值的长度大于零。
数列（非空表）为表：一、二。
输出数列的长度。
"""

REFINED_MAP_LOOKUP = """成绩将文本映射到数值。
语文成绩基于成绩，值在运行时校验：
    返回以值、“语文”求映射含键。
甲（语文成绩）为成绩：［“语文”为九十］。
输出以甲、“语文”求取映射。
"""

TYPE_BUILTIN = """甲（八位有符号整数）为三。
乙（六十四位无符号整数）为四。
丙（任意）为甲。
输出甲的类型、“　”、乙的类型、“　”、丙的类型。
"""

ANY_RECORD_STORE = """位置由横（数值）、纵（数值）组成。
甲（任意）为位置：横为三、纵为四。
甲的横变为五。
输出甲的横。
"""

ENUM_REFINEMENT = """形状分为圆形、矩形。
圆值基于形状，值在运行时校验：
    返回值的枚举名等于“圆形”。
甲（圆值）为形状：圆形。
输出甲的枚举名。
"""

SELF_CYCLE = """自环函数接受甲（整数）：
    返回求甲的自环。
"""

OMITTED_PARAMS = """加一函数接受甲：
    返回甲加一。
输出以三求加一。
"""

ANY_OUTPUT = """甲（任意）为三。
输出甲。
"""

ANY_ARITHMETIC = """甲（任意）为“文”。
输出甲减一。
"""

UNTYPED_TABLE = """数列为表：一、二。
数列追加“文”。
输出数列。
"""

TYPED_TABLE_STRICT = """数列（表（整数））为表：一、二。
数列追加“文”。
"""


# 运行错误统一协议：退出码 2、诊断写入标准错误，形如
# `运行错误[R代号]（文件：第 行第 列）：说明`；细化链报告首个失败层名。
RUNTIME_ERROR_STDERR = {
    "细化运行时拒绝": ["值不符合细化类型「素数」"],
    "细化运行时链拒绝": ["值不符合细化类型「偶」"],
    "任意动态错误": ["动态运算「减」不适用于类型「文本」"],
    "任意取项错误": ["动态运算「读取元素」不适用于类型「整数」"],
    "细化记录拒绝运行": ["值不符合细化类型「正点」"],
    "细化表拒绝运行": ["值不符合细化类型「首位二表」"],
    "细化映射拒绝运行": ["值不符合细化类型「含数学」"],
    "细化赋值运行时拒绝": ["值不符合细化类型「正数」"],
    "细化参数运行时拒绝": ["值不符合细化类型「正数」"],
    "细化返回运行时拒绝": ["值不符合细化类型「正数」"],
    "细化链内层名称": ["值不符合细化类型「正数」"],
    "细化返回内层名称": ["值不符合细化类型「正数」"],
    "任意追加错误": ["动态运算「添加元素」不适用于类型「整数」"],
    "任意置项错误": ["动态运算「置元素」不适用于类型「文本」"],
    "任意长度错误": ["动态运算「长度」不适用于类型「整数」"],
}

def check_source(sun, work: Path, name: str, text: str, expect_diagnostics: bool):
    source = work / f"{name}.sun"
    source.write_text("#语言 中文\n" + text, encoding="utf-8")
    completed = run_cmd(
        [sun, "check", "--backend", "原生", "--target", "windows-x86_64", source]
    )
    diagnostics = decode(completed.stdout) + decode(completed.stderr)
    if expect_diagnostics:
        return completed.returncode != 0 and "message" in diagnostics, diagnostics
    return completed.returncode == 0 and "message" not in diagnostics, diagnostics


def build_and_run(sun, work: Path, name: str, text: str, template: Path):
    project = make_project(work / name, template, package_name="语言值用例")
    (project / "src" / "main.sun").write_text(
        "#语言 中文\n" + text, encoding="utf-8"
    )
    completed, artifacts = build_project(sun, project, "windows-x86_64")
    if completed.returncode != 0 or not artifacts:
        return None, detail_of(completed)
    ran = run_cmd([artifacts[0]], timeout=60)
    return (ran.returncode, decode(ran.stdout), decode(ran.stderr)), ""


def _check_case(
    reporter,
    *,
    sun: Path,
    work: Path,
    name: str,
    text: str,
    expect_diagnostics: bool,
) -> None:
    ok, diagnostics = check_source(sun, work, name, text, expect_diagnostics)
    reporter.check(ok, f"{name} 检查", diagnostics[-400:])


def _run_case(
    reporter,
    *,
    sun: Path,
    work: Path,
    template: Path,
    name: str,
    text: str,
    expected_code: int,
    expected_stdout: str | None,
) -> None:
    outcome, failure = build_and_run(sun, work, name, text, template)
    if outcome is None:
        reporter.fail(f"{name} 构建", failure)
        return
    code, stdout, stderr = outcome
    if expected_stdout is None:
        detail = (stdout + stderr)[-200:]
        fragments = ["运行错误[R1001]", "（main.sun：第 "]
        fragments.extend(RUNTIME_ERROR_STDERR[name])
        reporter.check(
            code == expected_code and
            stdout == "" and
            all(fragment in stderr for fragment in fragments),
            f"{name} 运行",
            f"退出码={code} 输出={detail!r}",
        )
    else:
        reporter.check(
            code == expected_code and stdout == expected_stdout,
            f"{name} 运行",
            f"退出码={code} 输出={stdout!r}",
        )


CHECK_CASES = (
    ("细化编译时通过", COMPILE_TIME_OK, False),
    ("细化编译时拒绝", COMPILE_TIME_FAIL, True),
    ("细化链拒绝", COMPILE_TIME_CHAIN, True),
    ("细化运行时声明", RUNTIME_OK, False),
    ("前向推断", FORWARD_INFER, False),
    ("无基准自环", SELF_CYCLE, True),
    ("省略参数类型", OMITTED_PARAMS, False),
    ("任意输出", ANY_OUTPUT, False),
    ("任意动态运算", ANY_ARITHMETIC, False),
    ("未标注表放宽", UNTYPED_TABLE, False),
    ("标注表严格", TYPED_TABLE_STRICT, True),
    ("前向链推断", FORWARD_CHAIN, False),
    ("基准互递归推断", MUTUAL_RECURSION, False),
    ("返回类型冲突", CONFLICTING_RETURNS, True),
    ("任意真伪值", ANY_BOOLEAN, False),
    ("任意表取项", ANY_INDEX, False),
    ("任意取项类型错误", ANY_INDEX_INVALID, False),
    ("任意记录字段", ANY_RECORD_FIELD, False),
    ("任意类型键判断", ANY_TYPE_KEY, False),
    ("任意长度", ANY_LENGTH, False),
    ("细化记录运行时通过", RUNTIME_RECORD_REFINEMENT, False),
    ("细化记录运行时拒绝", RUNTIME_RECORD_VIOLATION, False),
    ("细化表运行时通过", RUNTIME_TABLE_REFINEMENT, False),
    ("细化表运行时拒绝", RUNTIME_TABLE_VIOLATION, False),
    ("细化映射运行时通过", RUNTIME_MAP_REFINEMENT, False),
    ("细化映射运行时拒绝", RUNTIME_MAP_VIOLATION, False),
    ("细化枚举运行时通过", ENUM_REFINEMENT, False),
    ("省略参数动态成员", OMITTED_PARAMS_DYNAMIC, False),
    ("细化常量引用通过", REFINED_CONSTANT, False),
    ("细化常量引用拒绝", REFINED_CONSTANT_FAIL, True),
    ("细化文本编译时拒绝", TEXT_REFINEMENT_FAIL, True),
    ("编译期语句组谓词", PURE_STATEMENT_GROUP, False),
    ("编译期副作用拒绝", SIDE_EFFECT_PREDICATE, True),
    ("任意值细化判断", ANY_REFINED_TEST, False),
    ("细化赋值编译时拒绝", REFINED_ASSIGN_COMPILE, True),
    ("细化参数编译时拒绝", REFINED_PARAM_COMPILE, True),
)

RUN_CASES = (
    ("细化编译时求值", COMPILE_TIME_OK, 0, "17\n"),
    ("细化运行时通过", RUNTIME_OK, 0, "17\n"),
    ("细化运行时拒绝", RUNTIME_VIOLATION, 2, None),
    ("细化运行时链通过", RUNTIME_CHAIN_OK, 0, "2\n"),
    ("细化运行时链拒绝", RUNTIME_CHAIN_VIOLATION, 2, None),
    ("是判定", IS_JUDGMENT, 0, "四是偶数\n三不是偶数\n"),
    ("前向推断运行", FORWARD_INFER, 0, "25.000000\n"),
    ("省略参数运行", OMITTED_PARAMS, 0, "4\n"),
    ("任意输出运行", ANY_OUTPUT, 0, "3\n"),
    ("任意动态错误", ANY_ARITHMETIC, 2, None),
    ("未标注表运行", UNTYPED_TABLE, 0, "表：1、2、文\n"),
    ("前向链运行", FORWARD_CHAIN, 0, "6.000000\n"),
    ("基准前向推断运行", FORWARD_SEEDED, 0, "5\n"),
    ("基准互递归运行", MUTUAL_RECURSION, 0, "真\n"),
    ("任意真伪运行", ANY_BOOLEAN, 0, "真\n真\n"),
    ("任意表取项运行", ANY_INDEX, 0, "7\n"),
    ("任意取项错误", ANY_INDEX_INVALID, 2, None),
    ("任意记录字段运行", ANY_RECORD_FIELD, 0, "3.000000\n4.000000\n"),
    ("任意类型键运行", ANY_TYPE_KEY, 0, "真\n假\n"),
    ("任意长度运行", ANY_LENGTH, 0, "2\n"),
    ("细化记录通过运行", RUNTIME_RECORD_REFINEMENT, 0, "通过\n"),
    ("细化记录拒绝运行", RUNTIME_RECORD_VIOLATION, 2, None),
    ("细化表通过运行", RUNTIME_TABLE_REFINEMENT, 0, "通过\n"),
    ("细化表拒绝运行", RUNTIME_TABLE_VIOLATION, 2, None),
    ("细化映射通过运行", RUNTIME_MAP_REFINEMENT, 0, "通过\n"),
    ("细化映射拒绝运行", RUNTIME_MAP_VIOLATION, 2, None),
    ("细化枚举运行", ENUM_REFINEMENT, 0, "圆形\n"),
    ("细化文本运行", TEXT_REFINEMENT, 0, "雅言是一门用中文写程序的语言，讲究语序与标点。\n"),
    ("细化表长度运行", REFINED_TABLE_LENGTH, 0, "2\n"),
    ("细化映射取值运行", REFINED_MAP_LOOKUP, 0, "90.000000\n"),
    ("类型名运行", TYPE_BUILTIN, 0, "八位有符号整数\u3000六十四位无符号整数\u3000八位有符号整数\n"),
    ("任意记录置字段运行", ANY_RECORD_STORE, 0, "5.000000\n"),
    ("省略参数动态成员运行", OMITTED_PARAMS_DYNAMIC, 0, "4.000000\n2\n"),
    ("细化常量引用运行", REFINED_CONSTANT, 0, "4\n"),
    ("编译期语句组运行", PURE_STATEMENT_GROUP, 0, "17\n"),
    ("任意值细化判断运行", ANY_REFINED_TEST, 0, "真\n假\n真\n"),
    ("任意容器种类判断运行", CONTAINER_TYPE_TESTS, 0, "真\n假\n真\n真\n"),
    ("细化赋值运行时拒绝", REFINED_ASSIGN_RUNTIME, 2, None),
    ("细化参数运行时拒绝", REFINED_PARAM_RUNTIME, 2, None),
    ("细化返回运行时拒绝", REFINED_RETURN_RUNTIME, 2, None),
    ("细化链内层名称", REFINED_CHAIN_INNER_NAME, 2, None),
    ("任意追加运行", ANY_APPEND, 0, "表：1、2、文、真\n"),
    ("任意追加错误", ANY_APPEND_INVALID, 2, None),
    ("任意置项运行", ANY_ITEM_STORE, 0, "表：1、5\n"),
    ("任意置项错误", ANY_ITEM_STORE_INVALID, 2, None),
    ("任意长度错误", ANY_DYNAMIC_LENGTH_ERROR, 2, None),
    ("细化返回内层名称", REFINED_CHAIN_RETURN, 2, None),
)


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("语言值系统")
    with WorkDir("values") as work:
        template = work / "占位.sun"
        write_file(template, PLACEHOLDER)
        tasks = [
            partial(
                _check_case,
                sun=sun,
                work=work,
                name=name,
                text=text,
                expect_diagnostics=expect_diagnostics,
            )
            for name, text, expect_diagnostics in CHECK_CASES
        ]
        tasks.extend(
            partial(
                _run_case,
                sun=sun,
                work=work,
                template=template,
                name=name,
                text=text,
                expected_code=expected_code,
                expected_stdout=expected_stdout,
            )
            for name, text, expected_code, expected_stdout in RUN_CASES
        )
        并发执行(reporter, tasks)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
