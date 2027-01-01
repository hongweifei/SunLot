#!/usr/bin/env python3
"""编译缓存端到端验证：缓存命中与不命中时产物逐字节一致。

对同一个导入 `moonbitlang/core/array` 的工程：
- 冷构建（缓存为空）得到基准产物与基准摘要；
- 热构建（缓存命中）产物必须与基准逐字节一致；
- 删除共享缓存目录后重建，产物同样必须逐字节一致；
- 整个 `_build` 删除后重建，产物同样必须逐字节一致。
构建产物位于 `测试/target/sunlot-tests/cache/`，结束前清理。
"""

from __future__ import annotations

import hashlib
import shutil
import sys
from pathlib import Path

from 辅助 import (  # noqa: E402
    Reporter,
    WorkDir,
    detail_of,
    repo_root,
    resolve_sun,
    run_cmd,
    write_executable_project,
)

HERE = Path(__file__).resolve().parent
FIXTURE = HERE / "用例" / "数组缓存.mbt"
TARGET = "windows-x86_64"
PROFILE = "debug"
IMPORTS = {"moonbitlang/core/array": "array"}


def _shared_cache_dir() -> Path:
    """共享语义缓存根：与编译器 `cache_root` 一致（源码树 `_build/共享缓存/...`）。"""
    return repo_root() / "_build" / "共享缓存" / TARGET / PROFILE / "obj" / "缓存"


def _project_cache_dir(project: Path) -> Path:
    """工程内缓存目录：缓存迁移到共享根后，这里不再产生条目。"""
    return project / "_build" / TARGET / PROFILE / "obj" / "缓存"


def _bin_dir(project: Path) -> Path:
    return project / "_build" / TARGET / PROFILE / "bin"


def _artifact_bytes(project: Path) -> bytes:
    """读取工程唯一的构建产物字节。"""
    candidates = sorted(path for path in _bin_dir(project).glob("*") if path.is_file())
    if not candidates:
        raise AssertionError(f"未找到构建产物：{_bin_dir(project)}")
    return candidates[0].read_bytes()


def _build(sun: Path, project: Path):
    return run_cmd(
        [
            sun,
            "build",
            "--backend",
            "原生",
            "--target",
            TARGET,
            "--profile",
            PROFILE,
        ],
        cwd=project,
        timeout=600,
    )


def _digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _run_case(reporter: Reporter, *, sun: Path, work: Path) -> None:
    project = write_executable_project(
        work / "cache_case",
        "缓存用例",
        source=FIXTURE.read_text(encoding="utf-8"),
        imports=IMPORTS,
        source_name="main.mbt",
    )

    cold = _build(sun, project)
    if cold.returncode != 0:
        reporter.fail("冷构建", f"期望成功；实际 {detail_of(cold)}")
        return
    baseline = _artifact_bytes(project)
    shared_entries = sorted(_shared_cache_dir().glob("*.cache"))
    if not reporter.check(
        len(shared_entries) > 0,
        "冷构建写入共享缓存条目",
        f"期望共享缓存目录存在条目；实际 {_shared_cache_dir()} 为空",
    ):
        return
    local_entries = sorted(_project_cache_dir(project).glob("*.cache"))
    reporter.check(
        len(local_entries) == 0,
        "工程内缓存目录不再产生条目",
        f"期望工程内 {_project_cache_dir(project)} 无条目；实际 {len(local_entries)} 条",
    )

    warm = _build(sun, project)
    if not reporter.check(
        warm.returncode == 0,
        "热构建成功",
        f"期望成功；实际 {detail_of(warm)}",
    ):
        return
    reporter.check(
        _artifact_bytes(project) == baseline,
        "缓存命中与不命中产物逐字节一致",
        f"冷构建摘要={_digest(baseline)}，热构建摘要={_digest(_artifact_bytes(project))}",
    )

    shutil.rmtree(_shared_cache_dir(), ignore_errors=True)
    rebuilt = _build(sun, project)
    reporter.check(
        rebuilt.returncode == 0 and _artifact_bytes(project) == baseline,
        "删除缓存后重建产物逐字节一致",
        f"冷构建摘要={_digest(baseline)}，重建摘要={_digest(_artifact_bytes(project))}",
    )

    shutil.rmtree(project / "_build", ignore_errors=True)
    fresh = _build(sun, project)
    reporter.check(
        fresh.returncode == 0 and _artifact_bytes(project) == baseline,
        "清理构建目录后重建产物逐字节一致",
        f"冷构建摘要={_digest(baseline)}，重建摘要={_digest(_artifact_bytes(project))}",
    )


def main() -> int:
    try:
        sun = resolve_sun()
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    reporter = Reporter("编译缓存一致性")
    with WorkDir("cache") as work:
        _run_case(reporter, sun=sun, work=work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
