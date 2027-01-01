"""测试环境定位：仓库、MoonBit、sun 与 WSL。"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
from pathlib import Path


def repo_root() -> Path:
    return Path(__file__).resolve().parents[2]


def _moon_binary(home: Path) -> Path:
    exe = "moon.exe" if os.name == "nt" else "moon"
    return home / "bin" / exe


def moon_home() -> Path:
    """定位系统 MoonBit 安装目录；显式 MOON_HOME 优先。"""
    value = os.environ.get("MOON_HOME")
    if value:
        home = Path(value)
        if _moon_binary(home).is_file():
            return home
    found = shutil.which("moon") or shutil.which("moon.exe")
    if found:
        return Path(found).resolve().parent.parent
    installed = Path.home() / ".moon"
    if _moon_binary(installed).is_file():
        return installed
    raise RuntimeError(
        "错误：未找到系统 MoonBit 工具链 moon。请安装 MoonBit，确保 moon 位于 PATH，"
        "或设置 MOON_HOME 指向包含 bin/moon 或 bin/moon.exe 的安装目录。"
    )


def moon_executable() -> Path:
    return _moon_binary(moon_home())


def isolated_home() -> Path:
    """测试专用 HOME/USERPROFILE：落在仓库 `.tmp/测试主目录` 下，不读写宿主主目录。"""
    home = repo_root() / ".tmp" / "测试主目录"
    home.mkdir(parents=True, exist_ok=True)
    return home


def isolated_moon_env(extra: dict[str, str] | None = None) -> dict[str, str]:
    """隔离 MoonBit 子进程环境：固定 MOON_HOME，并把 HOME/USERPROFILE 指向仓库内目录。"""
    home = isolated_home()
    env = {
        "MOON_HOME": str(moon_home()),
        "HOME": str(home),
        "USERPROFILE": str(home),
        "XDG_CACHE_HOME": str(home / "缓存"),
        "XDG_CONFIG_HOME": str(home / "配置"),
        "XDG_DATA_HOME": str(home / "数据"),
    }
    if extra:
        env.update(extra)
    return env


def sun_candidates() -> list[Path]:
    root = repo_root()
    exe = "sun.exe" if os.name == "nt" else "sun"
    return [
        root / "_build" / "native" / "debug" / "build" / "驱动" / "sun" / exe,
        root / "_build" / "native" / "debug" / "build" / "驱动" / exe,
        root / "_build" / "native" / "debug" / "build" / "sun" / exe,
        root / "_build" / "native" / "debug" / "build" / exe,
    ]


def _discover_sun_after_build() -> Path | None:
    for path in sun_candidates():
        if path.is_file():
            return path
    build_dir = repo_root() / "_build" / "native" / "debug" / "build"
    if not build_dir.is_dir():
        return None
    for path in sorted(build_dir.rglob("sun.exe" if os.name == "nt" else "sun")):
        if "test" not in path.as_posix().lower() and path.is_file():
            return path
    return None


def resolve_sun(rebuild: bool = False) -> Path:
    override = os.environ.get("SUN_BIN")
    if override:
        path = Path(override)
        if path.is_file():
            return path
        raise RuntimeError(f"错误：SUN_BIN 指向的 sun 可执行文件不存在：{path}")
    found = _discover_sun_after_build()
    if found is not None and not rebuild:
        return found
    moon_exe = moon_executable()
    env = dict(os.environ)
    env["MOON_HOME"] = str(moon_home())
    completed = subprocess.run(
        [
            str(moon_exe),
            "build",
            "src/驱动/sun",
            "--target",
            "native",
        ],
        cwd=str(repo_root()),
        env=env,
        capture_output=True,
    )
    found = _discover_sun_after_build()
    if completed.returncode != 0 or found is None:
        detail = (completed.stderr + completed.stdout).decode("utf-8", "replace")
        raise RuntimeError(
            "错误：未找到可由本仓库 moon build 产出的一体化 sun 可执行文件"
            "（期望路径 _build/native/debug/build/驱动/sun/sun.exe）。\n"
            f"构建退出码={completed.returncode}\n{detail[-1200:]}"
        )
    _apply_stack_reserve(env)
    return found


def _apply_stack_reserve(env: dict[str, str]) -> None:
    """自动重建后复用构建封装设置 64 MB 栈保留。

    MoonBit 原生产物默认栈保留仅 1 MB，编译器会在降级/优化/后端阶段栈溢出并
    静默以 0xFFFFFFFF 退出。这里调用 `工具/构建.py build`（含栈设置与回读核对），
    使自动重建路径与显式构建产出一模一样的二进制；失败时只提示不阻断测试。
    """
    wrapper = repo_root() / "工具" / "构建.py"
    if not wrapper.is_file():
        return
    completed = subprocess.run(
        [sys.executable, str(wrapper), "build"],
        cwd=str(repo_root()),
        env=env,
        capture_output=True,
    )
    if completed.returncode != 0:
        detail = (completed.stderr + completed.stdout).decode("utf-8", "replace")
        print(f"警告：设置编译器栈大小失败，测试继续使用现有二进制：{detail[-400:]}")


def selected_targets(defaults):
    """按显式 SUNLOT_TARGET 选择目标，默认返回套件目标矩阵。"""
    target = os.environ.get("SUNLOT_TARGET")
    if target:
        return ((target, target.startswith("linux-")),)
    return defaults
