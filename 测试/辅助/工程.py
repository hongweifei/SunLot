"""测试工程构造、构建与目标产物解析。"""

from __future__ import annotations

import os
import shutil
from pathlib import Path

from .环境 import repo_root
from .进程 import run_cmd


class WorkDir:
    """在仓库被忽略的 `测试/target/sunlot-tests/<name>` 下创建并清理工作目录。"""

    def __init__(self, name: str):
        # 并发测试进程共享仓库目标目录，工作目录名必须包含进程标识，
        # 否则一个测试进程的清理会删除另一个进程正在使用的工程与夹具。
        unique_name = f"{name}-{os.getpid()}"
        self.path = repo_root() / "测试" / "target" / "sunlot-tests" / unique_name
        self.path.mkdir(parents=True, exist_ok=True)

    def clean(self) -> None:
        if self.path.exists():
            shutil.rmtree(self.path, ignore_errors=True)

    def __enter__(self) -> Path:
        self.clean()
        self.path.mkdir(parents=True, exist_ok=True)
        return self.path

    def __exit__(self, *_exc) -> None:
        self.clean()


def make_project(
    project_dir: Path,
    source: Path,
    *,
    include_env: bool = False,
    package_name: str = "示例工程",
) -> Path:
    """生成最小 SunLot 工程：区块 DSL sun.mod、src/sun.pkg 与源文件。"""
    if project_dir.exists():
        shutil.rmtree(project_dir)
    (project_dir / "src").mkdir(parents=True, exist_ok=True)
    (project_dir / "sun.mod").write_text(
        "# 模块清单\n"
        "[模块]\n"
        f'名称 = "{package_name}"\n'
        '版本 = "0.1.0"\n'
        '许可证 = "Apache-2.0"\n',
        encoding="utf-8",
    )
    pkg_lines = ["# 包清单", "[包]", '类型 = "可执行"', ""]
    if include_env:
        pkg_lines.extend(["[导入]", '"moonbitlang/core/env" = "env"'])
    (project_dir / "src" / "sun.pkg").write_text(
        "\n".join(pkg_lines).rstrip() + "\n", encoding="utf-8"
    )
    filename = "main.sun" if source.suffix == ".sun" else "main.mbt"
    shutil.copyfile(source, project_dir / "src" / filename)
    return project_dir


def _all_files(directory: Path) -> set[Path]:
    return {p for p in directory.rglob("*") if p.is_file()}


def _artifact_magic_ok(path: Path, target: str) -> bool:
    try:
        head = path.read_bytes()[:4]
    except OSError:
        return False
    if target.startswith("windows-"):
        return head[:2] == b"MZ"
    return head == b"\x7fELF"


def build_project(
    sun: Path,
    project: Path,
    target: str,
    *,
    profile: str = "debug",
    timeout: int = 240,
):
    """在工程目录调用 `sun build`，返回 (结果, 新生成目标产物列表)。"""
    before = _all_files(project)
    args = [
        sun,
        "build",
        "--backend",
        "原生",
        "--target",
        target,
        "--profile",
        profile,
    ]
    completed = run_cmd(args, cwd=project, timeout=timeout)
    new_files = sorted(
        (_all_files(project) - before),
        key=lambda p: p.as_posix(),
    )
    artifacts = [p for p in new_files if _artifact_magic_ok(p, target)]
    return completed, artifacts


def expected_artifact_path(
    root: Path,
    target: str,
    profile: str,
    package_path: str,
) -> Path:
    """文档约定的默认产物路径 `_build/<目标>/<配置档>/bin/<完整包路径><扩展名>`。"""
    extension = ""
    if target.startswith("windows-"):
        extension = ".exe"
    elif target.startswith("bare-metal"):
        extension = ".elf"
    elif target == "wasm32":
        extension = ".wasm"
    return root / "_build" / target / profile / "bin" / (package_path + extension)


def run_project(
    sun: Path,
    project: Path,
    target: str,
    *,
    profile: str = "debug",
    args=(),
    timeout: int = 120,
):
    command = [
        sun,
        "run",
        "--backend",
        "原生",
        "--target",
        target,
        "--profile",
        profile,
    ]
    command.extend(args)
    return run_cmd(command, cwd=project, timeout=timeout)
