"""独立用例并发执行与确定性结果合并。"""

from __future__ import annotations

import os
from concurrent.futures import ThreadPoolExecutor
from typing import Callable, TypeVar

T = TypeVar("T")

断言记录 = tuple[bool, str, str]


class 检查收集器:
    """收集单个并行用例的断言，由主线程按用例顺序计入 Reporter。"""

    def __init__(self) -> None:
        self.记录: list[断言记录] = []

    def ok(self, name: str) -> None:
        self.记录.append((True, name, ""))

    def fail(self, name: str, detail: str) -> None:
        self.记录.append((False, name, detail))

    def check(self, condition: bool, name: str, detail: str = "") -> bool:
        if condition:
            self.ok(name)
            return True
        self.fail(name, detail or "断言失败")
        return False


def 用例并发度() -> int:
    """解析独立用例并发度：未设置时取 1～4，显式正整数原样使用。"""
    value = os.environ.get("SUNLOT_TEST_JOBS", "auto")
    if value == "auto":
        return max(1, min(4, os.cpu_count() or 1))
    try:
        number = int(value)
    except ValueError as exc:
        raise RuntimeError(f"错误：SUNLOT_TEST_JOBS 应为 auto 或正整数：{value}") from exc
    if number < 1:
        raise RuntimeError(f"错误：SUNLOT_TEST_JOBS 至少为 1：{value}")
    return number


def 并发执行(
    reporter,
    tasks: list[Callable[..., T]],
) -> list[T]:
    """并发执行独立用例任务，并按任务提交顺序把断言计入 reporter。

    每个任务接收一个检查收集器作为唯一位置参数；并发度大于 1 时任务在独立
    线程中运行，各自使用隔离的工作目录，主线程按提交顺序重放断言记录。
    """
    if not tasks:
        return []
    workers = min(用例并发度(), len(tasks))
    if workers <= 1:
        return [task(reporter) for task in tasks]
    collectors = [检查收集器() for _ in tasks]
    with ThreadPoolExecutor(
        max_workers=workers, thread_name_prefix="sunlot-case"
    ) as pool:
        futures = [
            pool.submit(task, collector)
            for task, collector in zip(tasks, collectors)
        ]
        results: list[T] = []
        try:
            for future, collector in zip(futures, collectors):
                value = future.result()
                for ok, name, detail in collector.记录:
                    if ok:
                        reporter.ok(name)
                    else:
                        reporter.fail(name, detail)
                results.append(value)
        except BaseException:
            for future in futures:
                future.cancel()
            raise
        return results
