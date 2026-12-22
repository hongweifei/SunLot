"""驱动端到端测试的工程夹具与清单构造辅助。"""

from __future__ import annotations

import shutil
from pathlib import Path
from typing import Any

from 辅助 import decode, parse_diagnostics, run_cmd


def _detail(completed) -> str:
    diagnostics = parse_diagnostics(completed)
    text = decode(completed.stderr + completed.stdout).strip()
    return (
        f"退出码={completed.returncode} 诊断={diagnostics[:2]} "
        f"输出={text[:400]!r}"
    )


def _write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def _module_manifest(
    name: str,
    *,
    version: str = "0.1.0",
    description: str = "工程管理测试模块",
    extra: str = "",
) -> str:
    text = (
        "# 模块清单\n"
        "[模块]\n"
        f'名称 = "{name}"\n'
        f'版本 = "{version}"\n'
        '许可证 = "Apache-2.0"\n'
        f'描述 = "{description}"\n'
    )
    if extra:
        text += "\n" + extra.rstrip() + "\n"
    return text


def _package_manifest(
    kind: str = "可执行",
    *,
    imports: dict[str, str] | None = None,
) -> str:
    lines = ["# 包清单", "[包]", f'类型 = "{kind}"']
    if imports:
        lines.extend(["", "[导入]"])
        for package_path in sorted(imports):
            lines.append(f'"{package_path}" = "{imports[package_path]}"')
    return "\n".join(lines) + "\n"


def _write_executable(
    root: Path,
    name: str,
    *,
    source: str = "#语言 中文\n输出“工程管理”。\n",
    extra_mod: str = "",
    imports: dict[str, str] | None = None,
    source_name: str = "main.sun",
) -> Path:
    if root.exists():
        shutil.rmtree(root)
    _write(root / "sun.mod", _module_manifest(name, extra=extra_mod))
    _write(root / "src" / "sun.pkg", _package_manifest("可执行", imports=imports))
    _write(root / "src" / source_name, source)
    return root


def _write_library(root: Path, name: str, *, extra_mod: str = "") -> Path:
    if root.exists():
        shutil.rmtree(root)
    _write(root / "sun.mod", _module_manifest(name, extra=extra_mod))
    _write(root / "src" / "sun.pkg", _package_manifest("库"))
    _write(
        root / "src" / "lib.sun",
        "#语言 中文\n本模块公开求和。\n"
        "求和函数接受甲（整数）、乙（整数），返回甲加乙。\n",
    )
    return root


def _is_subsequence_lines(original: str, updated: str) -> bool:
    """原始非空行是否按原相对顺序保留在更新文本中。"""
    remaining = [line for line in updated.splitlines() if line.strip()]
    start = 0
    for line in original.splitlines():
        if not line.strip():
            continue
        found = False
        for index in range(start, len(remaining)):
            if remaining[index] == line:
                start = index + 1
                found = True
                break
        if not found:
            return False
    return True


def _pick(mapping: dict[str, Any], *keys: str) -> Any:
    for key in keys:
        if key in mapping:
            return mapping[key]
    return None


def _base_check(
    sun: Path,
    cwd: Path,
    *extra: str,
    profile: str = "debug",
):
    return run_cmd(
        [
            sun,
            "check",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            profile,
            *extra,
        ],
        cwd=cwd,
    )
