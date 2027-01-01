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
        # 否则一个测试进程的清理会删除另一个进程正在使用的工程与测试样例。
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


def write_file(path: Path, text: str) -> None:
    """写入 UTF-8 文本并自动创建父目录。"""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def install_vendored_packages(project: Path, vendored: Path) -> None:
    """把测试样例的 vendored 依赖安装到工程的 `.mooncakes/`。

    测试样例沿用 MoonBit 官方布局：`<所有者>/<模块>` 下带 `moon.mod`。SunLot 与
    MoonBit 生态只识别 `.mooncakes` 一种依赖目录，不再提供第二套本地包格式。
    """
    if not vendored.is_dir():
        return
    target = project / ".mooncakes"
    shutil.copytree(vendored, target, dirs_exist_ok=True)


def module_manifest(
    name: str,
    *,
    version: str = "0.1.0",
    description: str | None = "工程管理测试模块",
    extra: str = "",
) -> str:
    """构造区块 DSL 模块清单；`description=None` 时省略描述字段。"""
    text = (
        "# 模块清单\n"
        "[模块]\n"
        f'名称 = "{name}"\n'
        f'版本 = "{version}"\n'
        '许可证 = "Apache-2.0"\n'
    )
    if description is not None:
        text += f'描述 = "{description}"\n'
    if extra:
        text += "\n" + extra.rstrip() + "\n"
    return text


def package_manifest(
    kind: str = "可执行",
    *,
    imports: dict[str, str] | None = None,
) -> str:
    """构造区块 DSL 包清单，导入表按键排序。"""
    lines = ["# 包清单", "[包]", f'类型 = "{kind}"']
    if imports:
        lines.extend(["", "[导入]"])
        for package_path in sorted(imports):
            lines.append(f'"{package_path}" = "{imports[package_path]}"')
    return "\n".join(lines) + "\n"


def write_executable_project(
    root: Path,
    name: str,
    *,
    source: str = "#语言 中文\n输出“工程管理”。\n",
    extra_mod: str = "",
    imports: dict[str, str] | None = None,
    source_name: str = "main.sun",
    description: str | None = "工程管理测试模块",
) -> Path:
    """在 `root` 重建可执行工程并写入源码。"""
    if root.exists():
        shutil.rmtree(root)
    write_file(
        root / "sun.mod",
        module_manifest(name, description=description, extra=extra_mod),
    )
    write_file(root / "src" / "sun.pkg", package_manifest("可执行", imports=imports))
    write_file(root / "src" / source_name, source)
    return root


def write_library_project(
    root: Path,
    name: str,
    *,
    extra_mod: str = "",
    description: str | None = "工程管理测试模块",
) -> Path:
    """在 `root` 重建最小库工程并写入公开求和源码。"""
    if root.exists():
        shutil.rmtree(root)
    write_file(
        root / "sun.mod",
        module_manifest(name, description=description, extra=extra_mod),
    )
    write_file(root / "src" / "sun.pkg", package_manifest("库"))
    write_file(
        root / "src" / "lib.sun",
        "#语言 中文\n本模块公开求和。\n"
        "求和函数接受甲（整数）、乙（整数），返回甲加乙。\n",
    )
    return root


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
    write_file(
        project_dir / "sun.mod",
        module_manifest(package_name, description=None),
    )
    imports = {"moonbitlang/core/env": "env"} if include_env else None
    write_file(
        project_dir / "src" / "sun.pkg",
        package_manifest("可执行", imports=imports),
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
    timeout: int = 2400,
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
