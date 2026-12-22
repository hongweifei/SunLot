"""驱动端到端套件聚合。"""

from __future__ import annotations

from pathlib import Path

from 辅助 import Reporter

from .清单 import _test_add_remove, _test_new
from .查询 import _test_tree_and_metadata
from .工作区 import _test_workspace_and_profiles
from .锁文件 import _test_lock
from .诊断 import _test_diagnostics_and_formats


def run(reporter: Reporter, sun: Path, work: Path) -> None:
    """运行工程管理相关的驱动端到端测试。"""
    _test_new(reporter, sun, work)
    _test_add_remove(reporter, sun, work)
    _test_lock(reporter, sun, work)
    _test_tree_and_metadata(reporter, sun, work)
    _test_workspace_and_profiles(reporter, sun, work)
    _test_diagnostics_and_formats(reporter, sun, work)
