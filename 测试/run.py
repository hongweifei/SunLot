#!/usr/bin/env python3
"""SunLot 测试统一入口。"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path

TEST_ROOT = Path(__file__).resolve().parent
REPO_ROOT = TEST_ROOT.parent
sys.path.insert(0, str(TEST_ROOT))

from 辅助 import isolated_moon_env, moon_executable, moon_home, parse_result, resolve_sun  # noqa: E402

INTEGRATION_ROOT = TEST_ROOT / "集成"
UNIT_ROOT = TEST_ROOT / "单元"
ROOT_SUITES = ("根检查", "根测试")
BENCH_SUITE = "基准"
MAX_INNER_JOBS = 4
MAX_AUTO_CONCURRENCY = 8
MAX_BUILD_SLOTS = 12
INNER_JOBS_ENV = "SUNLOT_TEST_JOBS"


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


def _parse_concurrency(value: str) -> int:
    """解析套件并发数：auto 按 CPU 核数四分之一分配套件槽，下限 2、上限 8。"""
    if value == "auto":
        cores = os.cpu_count() or 1
        return max(1, min(max(2, cores // 4), MAX_AUTO_CONCURRENCY))
    try:
        number = int(value)
    except ValueError as exc:
        raise ValueError("--并发 应为 auto 或正整数。") from exc
    if number < 1:
        raise ValueError("--并发 至少为 1。")
    return number


def _inner_jobs(concurrency: int) -> int:
    """按套件并发槽数分配单套件内部的独立用例并发度。

    串行模式关闭内部并发；并发模式下把全机并行构建槽控制在 ``MAX_BUILD_SLOTS``
    以内，使套件并发数乘以单套件并发度贴近该预算。实测每个构建进程独占一核
    的吞吐在超过预算后急剧下降，因此该预算避免内存与磁盘争抢造成整体退化。
    """
    if concurrency <= 1:
        return 1
    slots = min(os.cpu_count() or 1, MAX_BUILD_SLOTS)
    return max(1, min(MAX_INNER_JOBS, slots // concurrency))


def _env(sun: Path | None, inner_jobs: int) -> dict[str, str]:
    env = dict(os.environ)
    env.update(isolated_moon_env())
    env["PYTHONPATH"] = str(TEST_ROOT) + os.pathsep + env.get("PYTHONPATH", "")
    env[INNER_JOBS_ENV] = str(inner_jobs)
    if sun is not None:
        env["SUN_BIN"] = str(sun)
    return env


def _moon(
    args: list[str], cwd: Path, env: dict[str, str]
) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(moon_executable()), *args],
        cwd=str(cwd),
        env=env,
        capture_output=True,
    )


def _root_check(env: dict[str, str]) -> tuple[bool, int, int, str]:
    completed = _moon(["check"], REPO_ROOT, env)
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    return completed.returncode == 0, 0, 0, text


def _root_test(env: dict[str, str]) -> tuple[bool, int, int, str]:
    completed = _moon(["test"], REPO_ROOT, env)
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    counts = parse_result(text)
    if counts is None:
        return False, 0, 1, text
    passed, failed = counts
    return completed.returncode == 0 and failed == 0, passed, failed, text


def _run_integration(
    suite: Suite, target: str | None, env: dict[str, str]
) -> tuple[bool, int, int, str]:
    child_env = env
    if target:
        child_env = dict(env)
        child_env["SUNLOT_TARGET"] = target
    completed = subprocess.run(
        [sys.executable, "-m", suite.target],
        cwd=str(TEST_ROOT),
        env=child_env,
        capture_output=True,
    )
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    counts = parse_result(text)
    if counts is None:
        return False, 0, 1, text
    passed, failed = counts
    return completed.returncode == 0 and failed == 0, passed, failed, text


def _run_unit(suite: Suite, env: dict[str, str]) -> tuple[bool, int, int, str]:
    completed = _moon(
        ["test", "-p", suite.target, "--target", "native"], TEST_ROOT, env
    )
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    passed, failed = parse_result(text) or (0, 1)
    return completed.returncode == 0 and failed == 0, passed, failed, text


def _run_bench(env: dict[str, str]) -> tuple[bool, int, int, str]:
    workers = max(2, min(8, os.cpu_count() or 1))
    completed = subprocess.run(
        [
            sys.executable,
            str(REPO_ROOT / "基准" / "run.py"),
            "--模式",
            "验证",
            "--并发",
            str(workers),
            "--重复",
            "1",
            "--预热",
            "0",
        ],
        cwd=str(REPO_ROOT),
        env=env,
        capture_output=True,
    )
    text = (completed.stdout + completed.stderr).decode("utf-8", "replace")
    counts = parse_result(text)
    if counts is None:
        return False, 0, 1, text
    passed, failed = counts
    return completed.returncode == 0 and failed == 0, passed, failed, text


def _execute_suite(
    suite: Suite,
    target: str | None,
    env: dict[str, str],
) -> tuple[bool, int, int, str]:
    if suite.kind == "根检查":
        return _root_check(env)
    if suite.kind == "根测试":
        return _root_test(env)
    if suite.kind == "集成":
        return _run_integration(suite, target, env)
    if suite.kind == "基准":
        return _run_bench(env)
    return _run_unit(suite, env)


def _suite_weight(suite: Suite) -> int:
    """估算套件工作量：测试样例源文件字节数加上该套件内的 `sun` 构建调用次数。

    集成套件每个构建都独立编译整个运行库，耗时与测试样例规模弱相关而与构建次数
    强相关；因此用「字节数 + 构建调用加权」作为长任务优先排序的粗略权重。
    """
    if suite.kind != "集成":
        return 0
    directory = INTEGRATION_ROOT / suite.name
    total = 0
    for path in directory.rglob("*"):
        if not path.is_file():
            continue
        relative = path.relative_to(directory)
        if any(part in ("_build", ".mooncakes", "__pycache__") for part in relative.parts):
            continue
        try:
            size = path.stat().st_size
        except OSError:
            continue
        total += size
        if path.suffix == ".py":
            try:
                text = path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            total += text.count("build_project(") * 8192
            total += text.count('"build"') * 8192
    return total


def _lanes(selected: list[str], suites: dict[str, Suite]) -> list[list[str]]:
    """构造执行顺序：共享构建目录的套件按顺序连接，其余套件按估算工作量降序入队。

    根检查/根测试链与单元链先行入队；基准体积大、内部已有并发，单列一槽；
    其余套件按测试样例规模与构建次数加权从重到轻排列，使长任务尽早占用并发槽。
    """
    root_lane: list[str] = []
    unit_lane: list[str] = []
    bench_lanes: list[list[str]] = []
    other: list[tuple[int, int, str]] = []
    for index, name in enumerate(selected):
        kind = suites[name].kind
        if kind in ("根检查", "根测试"):
            root_lane.append(name)
        elif kind == "单元":
            unit_lane.append(name)
        elif kind == "基准":
            bench_lanes.append([name])
        else:
            other.append((- _suite_weight(suites[name]), index, name))
    lanes: list[list[str]] = []
    if root_lane:
        lanes.append(root_lane)
    if unit_lane:
        lanes.append(unit_lane)
    lanes.extend(bench_lanes)
    lanes.extend([[name] for _weight, _index, name in sorted(other)])
    return lanes


def _run_selected(
    selected: list[str],
    suites: dict[str, Suite],
    target: str | None,
    env: dict[str, str],
    concurrency: int,
) -> dict[str, tuple[bool, int, int, str]]:
    lanes = _lanes(selected, suites)
    if concurrency <= 1 or len(selected) <= 1:
        return {
            name: _execute_suite(suites[name], target, env) for name in selected
        }
    workers = min(concurrency, len(lanes))

    def run_lane(names: list[str]) -> list[tuple[str, tuple[bool, int, int, str]]]:
        return [
            (name, _execute_suite(suites[name], target, env)) for name in names
        ]

    results: dict[str, tuple[bool, int, int, str]] = {}
    with ThreadPoolExecutor(
        max_workers=workers, thread_name_prefix="sunlot-suite"
    ) as pool:
        for lane_results in pool.map(run_lane, lanes):
            for name, result in lane_results:
                results[name] = result
    return results


def _print_result(name: str, ok: bool, passed: int, failed: int, output: str) -> None:
    status = "通过" if ok else "失败"
    print(f"[{status}] {name}: 通过 {passed}，失败 {failed}")
    if not ok:
        fail_lines = [ln for ln in output.splitlines() if ln.startswith("[FAIL]")]
        if not fail_lines:
            print(output[-4000:])
            return
        for ln in fail_lines[:10]:
            print(ln)
        if len(fail_lines) > 10:
            print(f"…（其余 {len(fail_lines) - 10} 条失败省略）")


def main() -> int:
    parser = argparse.ArgumentParser(description="SunLot 测试统一入口")
    parser.add_argument("--全部", action="store_true", help="运行根检查、根测试与全部套件")
    parser.add_argument("--套件", nargs="+", metavar="名称", help="选择套件")
    parser.add_argument("--目标", help="传递目标三元组")
    parser.add_argument(
        "--并发",
        default="auto",
        metavar="N",
        help="套件并发数：auto 或正整数；1 为串行",
    )
    args = parser.parse_args()
    if args.全部 and args.套件:
        parser.error("--全部 与 --套件 不能同时使用")
    if not args.全部 and not args.套件:
        parser.error("请使用 --全部 或 --套件 选择测试范围")
    try:
        concurrency = _parse_concurrency(args.并发)
    except ValueError as exc:
        parser.error(str(exc))
    suites = discover_suites()
    selected = list(suites) if args.全部 else args.套件
    unknown = [name for name in selected if name not in suites]
    if unknown:
        parser.error("未知套件：" + "、".join(unknown))
    needs_sun = any(
        suites[name].kind in ("根检查", "根测试", "集成", "基准") for name in selected
    )
    sun: Path | None = None
    if needs_sun:
        try:
            sun = resolve_sun()
        except RuntimeError as exc:
            print(str(exc), file=sys.stderr)
            return 2
    env = _env(sun, _inner_jobs(concurrency))
    results = _run_selected(selected, suites, args.目标, env, concurrency)
    total_passed = total_failed = 0
    ok_all = True
    for name in selected:
        ok, passed, failed, output = results[name]
        _print_result(name, ok, passed, failed, output)
        total_passed += passed
        total_failed += failed
        ok_all = ok_all and ok
    print(f"\n总计：通过 {total_passed}，失败 {total_failed}")
    return 0 if ok_all else 1


if __name__ == "__main__":
    raise SystemExit(main())
