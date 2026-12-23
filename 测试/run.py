#!/usr/bin/env python3
"""SunLot 测试统一入口。"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

TEST_ROOT = Path(__file__).resolve().parent
REPO_ROOT = TEST_ROOT.parent
sys.path.insert(0, str(TEST_ROOT))

from 辅助 import moon_executable, moon_home, parse_result, resolve_sun  # noqa: E402

INTEGRATION_ROOT = TEST_ROOT / "集成"
UNIT_ROOT = TEST_ROOT / "单元"
ROOT_SUITES = ("根检查", "根测试")
BENCH_SUITE = "基准"
BENCH_REPEATS = 3


@dataclass(frozen=True)
class Suite:
    """已发现套件的调度描述。"""

    name: str
    kind: str
    target: str


def discover_integration(root: Path = INTEGRATION_ROOT) -> dict[str, str]:
    """按目录约定发现集成套件：`集成/<套件名>/套件.py`。"""
    suites: dict[str, str] = {}
    if not root.is_dir():
        return suites
    for entry in sorted(root.iterdir(), key=lambda path: path.name):
        if entry.is_dir() and (entry / "套件.py").is_file():
            suites[entry.name] = f"集成.{entry.name}.套件"
    return suites


def discover_unit(root: Path = UNIT_ROOT) -> dict[str, str]:
    """按目录约定发现单元套件：`单元/<套件名>/moon.pkg`。"""
    suites: dict[str, str] = {}
    if not root.is_dir():
        return suites
    for entry in sorted(root.iterdir(), key=lambda path: path.name):
        if entry.is_dir() and (entry / "moon.pkg").is_file():
            suites[entry.name] = f"单元/{entry.name}"
    return suites


def discover_suites(
    integration_root: Path = INTEGRATION_ROOT,
    unit_root: Path = UNIT_ROOT,
) -> dict[str, Suite]:
    """汇总根检查、根测试、目录发现的集成/单元套件与基准套件。"""
    suites: dict[str, Suite] = {}

    def register(suite: Suite) -> None:
        if suite.name in suites:
            raise RuntimeError(f"错误：套件名称重复：{suite.name}")
        suites[suite.name] = suite

    for name in ROOT_SUITES:
        register(Suite(name, name, name))
    for name, module in discover_integration(integration_root).items():
        register(Suite(name, "集成", module))
    for name, package in discover_unit(unit_root).items():
        register(Suite(name, "单元", package))
    register(Suite(BENCH_SUITE, "基准", BENCH_SUITE))
    return suites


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
    counts = parse_result(text)
    if counts is None:
        return False, 0, 1, text
    passed, failed = counts
    return completed.returncode == 0 and failed == 0, passed, failed, text


def _run_integration(suite: Suite, target: str | None) -> tuple[bool, int, int, str]:
    env = _env()
    if target:
        env["SUNLOT_TARGET"] = target
    completed = subprocess.run(
        [sys.executable, "-m", suite.target],
        cwd=str(TEST_ROOT),
        env=env,
        capture_output=True,
    )
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    counts = parse_result(text)
    if counts is None:
        return False, 0, 1, text
    passed, failed = counts
    return completed.returncode == 0 and failed == 0, passed, failed, text


def _run_unit(suite: Suite) -> tuple[bool, int, int, str]:
    completed = _moon(["test", "-p", suite.target, "--target", "native"], TEST_ROOT)
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    passed, failed = parse_result(text) or (0, 1)
    return completed.returncode == 0 and failed == 0, passed, failed, text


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
    counts = parse_result(text)
    if counts is None:
        return False, 0, 1, text
    passed, failed = counts
    return completed.returncode == 0 and failed == 0, passed, failed, text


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
    suites = discover_suites()
    selected = list(suites) if args.全部 else args.套件
    unknown = [name for name in selected if name not in suites]
    if unknown:
        parser.error("未知套件：" + "、".join(unknown))
    needs_sun = any(
        suites[name].kind in ("根检查", "根测试", "集成", "基准") for name in selected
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
        suite = suites[name]
        if suite.kind == "根检查":
            ok, passed, failed, output = _root_check()
        elif suite.kind == "根测试":
            ok, passed, failed, output = _root_test()
        elif suite.kind == "集成":
            ok, passed, failed, output = _run_integration(suite, args.目标)
        elif suite.kind == "基准":
            ok, passed, failed, output = _run_bench()
        else:
            ok, passed, failed, output = _run_unit(suite)
        _print_result(name, ok, passed, failed, output)
        total_passed += passed
        total_failed += failed
        ok_all = ok_all and ok
    print(f"\n总计：通过 {total_passed}，失败 {total_failed}")
    return 0 if ok_all else 1


if __name__ == "__main__":
    raise SystemExit(main())
