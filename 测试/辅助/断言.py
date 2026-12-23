"""测试断言与结果汇总。"""

from __future__ import annotations

import json
import re
import sys

RESULT_MARKER = "@@SUNLOT_RESULT@@"
CHINESE_SUMMARY_RE = re.compile(r"共 (\d+) 项，通过 (\d+)，失败 (\d+)")
MOON_SUMMARY_RE = re.compile(r"Total tests: (\d+), passed: (\d+), failed: (\d+)")


def emit_result(suite: str, passed: int, failed: int) -> None:
    """输出机器可读的结构化结果行，供统一入口解析。"""
    payload = json.dumps(
        {"suite": suite, "passed": passed, "failed": failed},
        ensure_ascii=False,
    )
    print(f"{RESULT_MARKER}{payload}")


def parse_result(text: str) -> tuple[int, int] | None:
    """解析结构化结果行；同时兼容既有中文汇总与 MoonBit 测试汇总。"""
    structured: tuple[int, int] | None = None
    for line in text.splitlines():
        stripped = line.strip()
        if not stripped.startswith(RESULT_MARKER):
            continue
        try:
            value = json.loads(stripped[len(RESULT_MARKER) :].strip())
        except json.JSONDecodeError:
            continue
        if (
            isinstance(value, dict)
            and type(value.get("passed")) is int
            and type(value.get("failed")) is int
        ):
            structured = (value["passed"], value["failed"])
    if structured is not None:
        return structured
    matches = CHINESE_SUMMARY_RE.findall(text)
    if matches:
        _, passed, failed = matches[-1]
        return int(passed), int(failed)
    matches = MOON_SUMMARY_RE.findall(text)
    if matches:
        _, passed, failed = matches[-1]
        return int(passed), int(failed)
    return None


class Reporter:
    """记录断言结果并输出确定性汇总。"""

    def __init__(self, suite: str):
        self.suite = suite
        self.passed = 0
        self.failed = 0
        self.failures: list[str] = []

    def ok(self, name: str) -> None:
        self.passed += 1
        print(f"[PASS] {name}")

    def fail(self, name: str, detail: str) -> None:
        self.failed += 1
        self.failures.append(f"{name}: {detail}")
        print(f"[FAIL] {name}: {detail}")

    def check(self, condition: bool, name: str, detail: str = "") -> bool:
        if condition:
            self.ok(name)
            return True
        self.fail(name, detail or "断言失败")
        return False

    def finish(self) -> int:
        total = self.passed + self.failed
        print(
            f"\n{self.suite}: 共 {total} 项，通过 {self.passed}，失败 {self.failed}"
        )
        emit_result(self.suite, self.passed, self.failed)
        if self.failures:
            print("失败清单：")
            for item in self.failures:
                print("  - " + item)
        return 0 if self.failed == 0 else 1


def fail_and_exit(message: str, code: int = 2) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(code)
