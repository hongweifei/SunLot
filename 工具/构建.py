#!/usr/bin/env python3
"""SunLot 构建封装：构建一体化编译器并统一提升进程栈大小。

MoonBit 原生可执行文件在 Windows 上的默认栈保留只有 1 MB，而编译器在
「运行库编译 / 降级 / 后端 codegen」的深递归阶段会打穿栈：表现为进程
静默以 0xFFFFFFFF 退出，stdout/stderr 全空、不产出产物、事件日志无崩溃
记录。MoonBit 工具链当前不提供链接参数开关（`moon build --help` 无相关
选项，工具链内也没有 link-args / stack 一类配置键），因此在构建完成后用
MSVC 的 `editbin /STACK` 改写产物。
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SUN_PACKAGE = "src/驱动/sun"
# 64 MB 对部分用例（如 `生态` 的 `跨包类型`）仍会间歇性打穿：同一用例在 64 MB 下
# 时而正常、时而静默 0xFFFFFFFF；256 MB 下稳定。栈保留是虚拟地址预留、按需提交，
# 取更大值没有实际内存代价。
STACK_RESERVE_BYTES = 256 * 1024 * 1024
ARTIFACT_LINE = re.compile(r"\bnative\s+(\S*sun(?:\.exe)?)\s*$")


def moon_executable() -> str:
    """定位 moon 可执行文件；显式 MOON_HOME 优先，其次 PATH 与默认安装目录。"""
    override = os.environ.get("MOON_HOME")
    if override:
        candidate = Path(override) / "bin" / ("moon.exe" if os.name == "nt" else "moon")
        if candidate.is_file():
            return str(candidate)
    found = shutil.which("moon") or shutil.which("moon.exe")
    if found:
        return found
    fallback = Path.home() / ".moon" / "bin" / ("moon.exe" if os.name == "nt" else "moon")
    if fallback.is_file():
        return str(fallback)
    raise SystemExit("错误：未找到 moon 可执行文件，请安装 MoonBit 或设置 MOON_HOME。")


def build_artifact(moon: str) -> Path:
    """执行 moon build 并返回一体化编译器的产物路径。"""
    completed = subprocess.run(
        [moon, "build", SUN_PACKAGE, "--target", "native"],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if completed.returncode != 0:
        sys.stderr.write(completed.stdout + completed.stderr)
        raise SystemExit(f"错误：moon build {SUN_PACKAGE} 失败，退出码 {completed.returncode}。")
    sys.stdout.write(completed.stdout)
    for line in completed.stdout.splitlines():
        matched = ARTIFACT_LINE.search(line.strip())
        if matched:
            candidate = Path(matched.group(1))
            if candidate.is_file():
                return candidate
    pattern = "sun.exe" if os.name == "nt" else "sun"
    candidates = sorted(
        REPO_ROOT.glob(f"_build/native/*/build/驱动/sun/{pattern}"),
        key=lambda item: item.stat().st_mtime,
    )
    if candidates:
        return candidates[-1]
    raise SystemExit("错误：未找到一体化编译器产物，请检查 moon build 的输出。")


def editbin_executable() -> str | None:
    """定位 MSVC 的 editbin.exe；找不到时返回 None。"""
    found = shutil.which("editbin")
    if found:
        return found
    base = Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)"))
    vswhere = base / "Microsoft Visual Studio" / "Installer" / "vswhere.exe"
    if vswhere.is_file():
        completed = subprocess.run(
            [
                str(vswhere),
                "-latest",
                "-products",
                "*",
                "-requires",
                "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
                "-find",
                "**/editbin.exe",
            ],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
        )
        for line in completed.stdout.splitlines():
            text = line.strip()
            if text.lower().endswith("editbin.exe") and "HostX64" in text:
                return text
    programs = Path(os.environ.get("ProgramFiles", r"C:\Program Files"))
    hits = sorted(programs.glob("Microsoft Visual Studio/**/HostX64/x64/editbin.exe"))
    if hits:
        return str(hits[-1])
    return None


def stack_reserve_of(artifact: Path) -> int | None:
    """读取产物当前栈保留字节数；工具缺失或解析失败时返回 None。"""
    dumpbin = editbin_executable()
    if dumpbin is None:
        return None
    dumpbin_path = Path(dumpbin).with_name("dumpbin.exe")
    if not dumpbin_path.is_file():
        return None
    completed = subprocess.run(
        [str(dumpbin_path), "/headers", str(artifact)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    matched = re.search(r"(\w+)\s+size of stack reserve", completed.stdout)
    if matched is None:
        return None
    return int(matched.group(1), 16)


def apply_stack_size(artifact: Path) -> None:
    """提升产物栈保留到 64 MB；Windows 上找不到 editbin 时明确报错而不静默跳过。"""
    if os.name != "nt":
        print(
            "提示：当前平台未设置栈大小（MoonBit 工具链无链接参数开关）；"
            "Windows 默认 1 MB 栈会导致编译器在降级/优化/后端阶段栈溢出并静默退出。"
        )
        return
    editbin = editbin_executable()
    if editbin is None:
        raise SystemExit(
            "错误：未找到 MSVC 的 editbin.exe，无法提升 sun 的栈大小。"
            f"默认 1 MB 栈会使编译器在降级/优化/后端阶段栈溢出并以 0xFFFFFFFF 静默退出。"
            f"请安装 Visual Studio C++ 生成工具，或手动执行 "
            f"editbin /STACK:{STACK_RESERVE_BYTES} {artifact}"
        )
    completed = subprocess.run(
        [editbin, f"/STACK:{STACK_RESERVE_BYTES}", str(artifact)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if completed.returncode != 0:
        sys.stderr.write(completed.stdout + completed.stderr)
        raise SystemExit(f"错误：editbin 改写 {artifact} 失败，退出码 {completed.returncode}。")
    reserve = stack_reserve_of(artifact)
    if reserve is None:
        print(f"提示：已对 {artifact} 执行 editbin /STACK:{STACK_RESERVE_BYTES}（未找到 dumpbin，跳过核对）。")
        return
    status = "OK" if reserve == STACK_RESERVE_BYTES else "不符"
    print(f"栈保留：{reserve} 字节（期望 {STACK_RESERVE_BYTES}，{status}）。")


def command_build(_: argparse.Namespace) -> int:
    """构建一体化编译器并提升其栈保留。"""
    moon = moon_executable()
    artifact = build_artifact(moon)
    apply_stack_size(artifact)
    print(f"产物：{artifact}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="SunLot 构建封装（含编译器栈大小设置）。")
    subcommands = parser.add_subparsers(dest="command", required=True)
    build_parser = subcommands.add_parser("build", help="构建一体化编译器并设置栈大小")
    build_parser.set_defaults(handler=command_build)
    args = parser.parse_args()
    return args.handler(args)


if __name__ == "__main__":
    raise SystemExit(main())
