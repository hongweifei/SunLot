#!/usr/bin/env python3
"""SunLot 测试统一入口。"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

TEST_ROOT = Path(__file__).resolve().parent
REPO_ROOT = TEST_ROOT.parent
sys.path.insert(0, str(TEST_ROOT))

from 辅助 import moon_executable, moon_home, resolve_sun  # noqa: E402

INTEGRATION = {
    "驱动": "集成.驱动.套件",
    "运行库": "集成.运行库.套件",
    "平台": "集成.平台.套件",
    "优化流程": "集成.优化流程.套件",
    "内建原语集成": "集成.内建原语.套件",
    "交叉验证": "集成.交叉验证.套件",
    "生态": "集成.生态.套件",
}
UNIT = {
    "双语法": "单元/双语法",
    "内建原语": "单元/内建原语",
    "优化": "单元/优化",
    "格式结构": "单元/格式结构",
}
ROOT_SUITES = ("根检查", "根测试")
BENCH_SUITE = "基准"
BENCH_REPEATS = 3
SUMMARY_RE = re.compile(r"共 (\d+) 项，通过 (\d+)，失败 (\d+)")


def _env() -> dict[str, str]:
    env = dict(os.environ)
    env["MOON_HOME"] = str(moon_home())
    env["PYTHONPATH"] = str(TEST_ROOT) + os.pathsep + env.get("PYTHONPATH", "")
    return env


def _moon(args: list[str], cwd: Path) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(moon_executable()), *args],
        cwd=str(cwd),
        env=_env(),
        capture_output=True,
    )


def _root_check() -> tuple[bool, int, int, str]:
    completed = _moon(["check"], REPO_ROOT)
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    return completed.returncode == 0, 0, 0, text


def _root_test() -> tuple[bool, int, int, str]:
    completed = _moon(["test"], REPO_ROOT)
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    matches = re.findall(r"Total tests: (\d+), passed: (\d+), failed: (\d+)", text)
    if not matches:
        return False, 0, 1, text
    total, passed, failed = matches[-1]
    return completed.returncode == 0 and int(failed) == 0, int(passed), int(failed), text


def _run_integration(name: str, target: str | None) -> tuple[bool, int, int, str]:
    module = INTEGRATION[name]
    env = _env()
    if target:
        env["SUNLOT_TARGET"] = target
    completed = subprocess.run(
        [sys.executable, "-m", module],
        cwd=str(TEST_ROOT),
        env=env,
        capture_output=True,
    )
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    matches = SUMMARY_RE.findall(text)
    if not matches:
        return False, 0, 1, text
    _, passed, failed = matches[-1]
    return completed.returncode == 0 and int(failed) == 0, int(passed), int(failed), text


def _run_unit(name: str) -> tuple[bool, int, int, str]:
    package = UNIT[name]
    completed = _moon(["test", "-p", package, "--target", "native"], TEST_ROOT)
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    matches = re.findall(r"Total tests: (\d+), passed: (\d+), failed: (\d+)", text)
    if not matches:
        total, passed, failed = 0, 0, 1
    else:
        total, passed, failed = matches[-1]
    return completed.returncode == 0 and int(failed) == 0, int(passed), int(failed), text


def _run_bench() -> tuple[bool, int, int, str]:
    completed = subprocess.run(
        [
            sys.executable,
            str(REPO_ROOT / "基准" / "run.py"),
            "--重复",
            str(BENCH_REPEATS),
            "--预热",
            "1",
            "--基线",
            str(REPO_ROOT / "基准" / "基线.json"),
        ],
        cwd=str(REPO_ROOT),
        env=_env(),
        capture_output=True,
    )
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    matches = SUMMARY_RE.findall(text)
    if not matches:
        return False, 0, 1, text
    _, passed, failed = matches[-1]
    return completed.returncode == 0 and int(failed) == 0, int(passed), int(failed), text


def _print_result(name: str, ok: bool, passed: int, failed: int, output: str) -> None:
    status = "通过" if ok else "失败"
    print(f"[{status}] {name}: 通过 {passed}，失败 {failed}")
    if not ok:
        print(output[-4000:])


def main() -> int:
    parser = argparse.ArgumentParser(description="SunLot 测试统一入口")
    parser.add_argument("--全部", action="store_true", help="运行根检查、根测试与全部套件")
    parser.add_argument("--套件", nargs="+", metavar="名称", help="选择套件")
    parser.add_argument("--目标", help="传递目标三元组")
    args = parser.parse_args()
    if args.全部 and args.套件:
        parser.error("--全部 与 --套件 不能同时使用")
    if not args.全部 and not args.套件:
        parser.error("请使用 --全部 或 --套件 选择测试范围")
    suites = ROOT_SUITES + tuple(INTEGRATION) + tuple(UNIT) + (BENCH_SUITE,)
    selected = list(suites) if args.全部 else args.套件
    unknown = [name for name in selected if name not in suites]
    if unknown:
        parser.error("未知套件：" + "、".join(unknown))
    needs_sun = any(
        name in ROOT_SUITES or name in INTEGRATION or name == BENCH_SUITE
        for name in selected
    )
    if needs_sun:
        try:
            sun = resolve_sun()
        except RuntimeError as exc:
            print(str(exc), file=sys.stderr)
            return 2
        os.environ["SUN_BIN"] = str(sun)
    total_passed = total_failed = 0
    ok_all = True
    for name in selected:
        if name == "根检查":
            ok, passed, failed, output = _root_check()
        elif name == "根测试":
            ok, passed, failed, output = _root_test()
        elif name in INTEGRATION:
            ok, passed, failed, output = _run_integration(name, args.目标)
        elif name == BENCH_SUITE:
            ok, passed, failed, output = _run_bench()
        else:
            ok, passed, failed, output = _run_unit(name)
        _print_result(name, ok, passed, failed, output)
        total_passed += passed
        total_failed += failed
        ok_all = ok_all and ok
    print(f"\n总计：通过 {total_passed}，失败 {total_failed}")
    return 0 if ok_all else 1


if __name__ == "__main__":
    raise SystemExit(main())
