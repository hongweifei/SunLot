"""测试断言与结果汇总。"""

from __future__ import annotations

import sys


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
        if self.failures:
            print("失败清单：")
            for item in self.failures:
                print("  - " + item)
        return 0 if self.failed == 0 else 1


def fail_and_exit(message: str, code: int = 2) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(code)
