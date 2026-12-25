"""驱动端到端工程管理用例任务表。"""

from __future__ import annotations

from .清单 import _test_add_remove, _test_new
from .查询 import _test_tree_and_metadata
from .工作区 import _test_workspace_and_profiles
from .锁文件 import _test_lock
from .诊断 import _test_diagnostics_and_formats

TASKS = (
    _test_new,
    _test_add_remove,
    _test_lock,
    _test_tree_and_metadata,
    _test_workspace_and_profiles,
    _test_diagnostics_and_formats,
)
