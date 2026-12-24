#!/usr/bin/env python3
"""基准模型自检：组合顺序、后端校验、产物定位与基线结构。"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

BENCH_ROOT = Path(__file__).resolve().parent
REPO_ROOT = BENCH_ROOT.parent
sys.path.insert(0, str(BENCH_ROOT))

import run as bench  # noqa: E402

PASSED = 0
EXPECTED_ORDER = [
    "moonc-native/debug/mbt",
    "moonc-C/debug/mbt",
    "moonc-C/release/mbt",
    "sun/mbt",
    "sun/sun",
]


def check(condition: bool, name: str) -> None:
    global PASSED
    if not condition:
        raise AssertionError(name)
    PASSED += 1


def test_combos() -> None:
    all_combos = bench.select_combos(list(bench.COMPILERS), list(bench.SURFACES))
    check(
        [combo.key for combo in all_combos] == EXPECTED_ORDER,
        "默认组合顺序为 native debug、C debug、C release、sun/mbt、sun/sun",
    )
    check(
        [combo.key for combo in bench.select_combos(["moonc"], ["mbt"])]
        == EXPECTED_ORDER[:3],
        "moonc 语法形式按 debug 在前、release 在后展开",
    )
    check(
        [combo.key for combo in bench.select_combos(["sun"], ["mbt", "sun"])]
        == ["sun/mbt", "sun/sun"],
        "SunLot 组合保持 mbt 在 sun 之前",
    )
    check(
        [combo.key for combo in bench.select_combos(["sun"], ["sun"])]
        == ["sun/sun"],
        "中文语法只选择 sun/sun",
    )
    check(
        [
            combo.key
            for combo in bench.select_combos(
                list(bench.COMPILERS),
                list(bench.SURFACES),
                ["moonc-native/debug/mbt", "moonc-C/release/mbt"],
            )
        ]
        == ["moonc-native/debug/mbt", "moonc-C/release/mbt"],
        "组合键筛选保持固定顺序",
    )
    for compilers, surfaces, keys in (
        (["moonc"], ["sun"], None),
        (list(bench.COMPILERS), list(bench.SURFACES), ["moonc-native/release/mbt"]),
    ):
        try:
            bench.select_combos(compilers, surfaces, keys)
        except ValueError as exc:
            message = str(exc)
            check(
                "无效组合" in message
                and "moonc-C/release/mbt" in message
                and "moonc-native/debug/mbt" in message,
                "无效组合给出可用组合提示",
            )
        else:
            raise AssertionError("无效组合应被拒绝")


def test_cli_invalid() -> None:
    for args, needle in (
        (["--编译器", "moonc", "--语法", "sun"], "moonc/sun"),
        (["--组合", "moonc-native/release/mbt"], "moonc-native/release/mbt"),
    ):
        completed = subprocess.run(
            [sys.executable, str(BENCH_ROOT / "run.py"), *args],
            cwd=str(REPO_ROOT),
            capture_output=True,
        )
        text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
        check(completed.returncode == 2, "非法组合返回退出码 2")
        check("无效组合" in text and needle in text, "非法组合输出明确诊断")


def test_expected_contract() -> None:
    values = {
        "启动": "基准启动\n",
        "文本": "27500\n",
        "数组": "799960000\n",
        "映射": "4500000\n",
        "记录": "399980000\n",
        "引用计数": "899970000\n",
        "函数调用": "13530000\n",
        "闭包": "25\n",
    }
    for sample in bench.SAMPLES:
        expected = values.get(sample.key, "")
        check(sample.expected == expected, f"{sample.key} 样本期望输出为等价程序共享值")
        for combo in bench.COMBOS:
            check(
                bench._expected_for(sample, combo) == expected,
                f"{sample.key}/{combo.key} 使用同一期望输出",
            )


def test_artifact_and_evidence() -> None:
    sandbox = BENCH_ROOT / "target" / f"自检-{bench.os.getpid()}"
    try:
        if sandbox.exists():
            bench.shutil.rmtree(sandbox)
        moon_c = sandbox / "moon-c"
        moon_dir = moon_c / "_build" / "native" / "release" / "build" / "cmd" / "main"
        moon_dir.mkdir(parents=True)
        (moon_dir / "main.exe").write_bytes(b"MZ" + b"\0" * 16)
        (moon_dir / "main.c").write_text("int main(void){return 0;}\n", encoding="utf-8")
        c_combo = bench.COMBO_BY_KEY["moonc-C/release/mbt"]
        found = bench._artifact(moon_c, "windows-x86_64", c_combo)
        check(found is not None and found.name == "main.exe", "C 后端产物定位选择 main.exe")
        ok, _, evidence = bench._moon_backend_evidence(moon_c, c_combo)
        check(ok and evidence["C源文件数"] == 1, "C 后端证据要求存在 C 源文件")

        moon_native = sandbox / "moon-native"
        native_dir = (
            moon_native / "_build" / "native" / "debug" / "build" / "cmd" / "main"
        )
        native_dir.mkdir(parents=True)
        (native_dir / "src.exe").write_bytes(b"\x7fELF" + b"\0" * 16)
        (native_dir / "src.o").write_bytes(b"\x7fELF" + b"\0" * 16)
        native_combo = bench.COMBO_BY_KEY["moonc-native/debug/mbt"]
        found_native = bench._artifact(moon_native, "linux-x86_64", native_combo)
        check(
            found_native is not None and found_native.name == "src.exe",
            "native 后端产物定位选择 ELF 可执行文件",
        )
        ok, _, evidence = bench._moon_backend_evidence(moon_native, native_combo)
        check(ok and evidence["C源文件数"] == 0, "native 后端证据要求无 C 源文件且存在对象文件")

        (native_dir / "main.c").write_text("int main(void){return 0;}\n", encoding="utf-8")
        ok, reason, _ = bench._moon_backend_evidence(moon_native, native_combo)
        check(not ok and "C 源文件" in reason, "native 后端出现 C 源文件时判定不符")

        sun_win = sandbox / "sun-win"
        sun_bin = sun_win / "_build" / "windows-x86_64" / "release" / "bin"
        sun_bin.mkdir(parents=True)
        (sun_bin / "样本.exe").write_bytes(b"MZ" + b"\0" * 16)
        sun_combo = bench.COMBO_BY_KEY["sun/sun"]
        found_sun = bench._artifact(sun_win, "windows-x86_64", sun_combo)
        check(found_sun is not None and found_sun.name == "样本.exe", "sun 产物定位选择 PE 文件")
    finally:
        if sandbox.exists():
            bench.shutil.rmtree(sandbox, ignore_errors=True)


def test_baseline_schema() -> None:
    sample = next(item for item in bench.SAMPLES if item.key == "启动")
    metrics = {
        "编译": {"中位毫秒": 1.0},
        "产物字节": 10,
        "运行": {"中位毫秒": 1.0},
        "峰值内存字节": 1,
        "吞吐次数每秒": 1.0,
    }
    combo_key = "moonc-native/debug/mbt"
    results = {"启动": {"windows-x86_64": {combo_key: metrics}}}
    unavailable = {"周期回收": {"windows-x86_64": {combo_key: "样本源文件缺失。"}}}
    env = {
        "生成时间": "2026-01-01T00:00:00+0000",
        "系统": "Windows",
        "架构": "AMD64",
    }
    document = bench._baseline_document(
        env,
        results,
        unavailable,
        5,
        1,
        ["windows-x86_64"],
        list(bench.COMBOS),
        [sample],
    )
    check(document["版本"] == 1, "基线版本为 1")
    check(document["组合顺序"] == EXPECTED_ORDER, "基线记录固定组合顺序")
    check(
        [item["键"] for item in document["组合"]] == EXPECTED_ORDER,
        "基线组合详情按固定顺序展开",
    )
    required = {"键", "编译器", "后端", "构建模式", "语法形式", "构建命令", "说明"}
    check(
        all(required <= set(item) for item in document["组合"]),
        "组合详情记录编译器、后端、构建模式与语法形式",
    )
    native = next(item for item in document["组合"] if item["键"] == "moonc-native/debug/mbt")
    check(
        native["后端"] == "native" and native["构建模式"] == "debug",
        "native 组合明确记录 debug 模式",
    )
    check(
        "仅在 debug 构建可用" in document["后端说明"]
        and "release" in document["后端说明"],
        "基线说明新 native 后端的构建模式限制",
    )
    check(
        document["运行配置"]["组合"] == EXPECTED_ORDER,
        "运行配置记录所选组合顺序",
    )
    check(
        document["样本"]["启动"]["结果"]["windows-x86_64"][combo_key] == metrics,
        "基线样本结果按目标与组合索引",
    )


def main() -> int:
    test_combos()
    test_cli_invalid()
    test_expected_contract()
    test_artifact_and_evidence()
    test_baseline_schema()
    print(f"基准模型自检通过 {PASSED} 项。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
