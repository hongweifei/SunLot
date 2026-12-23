"""依赖锁文件生成、排序、摘要与 --locked 校验。"""

from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path
from typing import Any

from 辅助 import (
    Reporter,
    detail_of,
    module_manifest,
    package_manifest,
    parse_diagnostics,
    run_cmd,
    write_file,
    write_library_project,
)


def _digest_ok(value: Any) -> bool:
    return isinstance(value, str) and re.fullmatch(r"sha256:[0-9a-f]{64}", value) is not None


def _lock_module(lock: dict[str, Any], name: str) -> dict[str, Any] | None:
    modules = lock.get("modules")
    if not isinstance(modules, list):
        return None
    for item in modules:
        if isinstance(item, dict) and item.get("name") == name:
            return item
    return None


def _test_lock(reporter: Reporter, sun: Path, work: Path) -> None:
    dep_yi = write_library_project(work / "乙依赖", "乙依赖")
    dep_jia = write_library_project(work / "甲依赖", "甲依赖")
    project = work / "锁工程"
    if project.exists():
        shutil.rmtree(project)
    write_file(
        project / "sun.mod",
        "# 依赖按非字典序声明，锁文件必须排序\n"
        "[模块]\n"
        '名称 = "锁工程"\n'
        '版本 = "0.1.0"\n'
        '许可证 = "Apache-2.0"\n'
        '描述 = "锁测试"\n'
        "\n"
        "[依赖.乙依赖]\n"
        '路径 = "../乙依赖"\n'
        "\n"
        "[依赖.甲依赖]\n"
        '路径 = "../甲依赖"\n',
    )
    write_file(project / "src" / "sun.pkg", package_manifest("可执行"))
    write_file(project / "src" / "main.sun", "#语言 中文\n输出“锁工程”。\n")

    locked_gen = run_cmd([sun, "lock"], cwd=project, timeout=120)
    lock_path = project / "sun.lock"
    lock_text = lock_path.read_text(encoding="utf-8") if lock_path.is_file() else ""
    lock: dict[str, Any] = {}
    try:
        lock = json.loads(lock_text) if lock_text else {}
    except json.JSONDecodeError:
        lock = {}
    modules = lock.get("modules") if isinstance(lock.get("modules"), list) else []
    module_names = [m.get("name") for m in modules if isinstance(m, dict)]
    root = _lock_module(lock, "锁工程")
    root_sources = root.get("sources", {}) if isinstance(root, dict) else {}
    source_keys = list(root_sources.keys()) if isinstance(root_sources, dict) else []
    digest_values = (
        list(root_sources.values()) if isinstance(root_sources, dict) else []
    )
    dependency_names = (
        [d.get("name") for d in root.get("dependencies", []) if isinstance(d, dict)]
        if isinstance(root, dict) and isinstance(root.get("dependencies"), list)
        else []
    )
    expected_dep_order = sorted(["乙依赖", "甲依赖"])
    expected_module_order = sorted(module_names)
    root_required = (
        root.get("requiredPackages", []) if isinstance(root, dict) else []
    )
    dep_required_ok = True
    if isinstance(root, dict) and isinstance(root.get("dependencies"), list):
        for dep in root["dependencies"]:
            if not isinstance(dep, dict):
                dep_required_ok = False
                break
            required = dep.get("requiredPackages")
            if not isinstance(required, list) or required != sorted(required):
                dep_required_ok = False
                break
    reporter.check(
        locked_gen.returncode == 0
        and isinstance(lock.get("schemaVersion"), str)
        and lock.get("schemaVersion") == "1"
        and isinstance(lock.get("generatedBy"), str)
        and str(lock.get("generatedBy")).startswith("sun")
        and module_names == expected_module_order
        and "锁工程" in module_names
        and source_keys == sorted(source_keys)
        and digest_values
        and all(_digest_ok(v) for v in digest_values)
        and isinstance(root_required, list)
        and root_required == sorted(root_required)
        and dep_required_ok
        and dependency_names == expected_dep_order,
        "sun lock 生成确定性排序与摘要",
        (
            f"实际 {detail_of(locked_gen)} lock={lock_text[:800]!r} "
            f"模块序={module_names} 依赖序={dependency_names} 源键={source_keys}"
        ),
    )

    # 摘要与真实文件内容对应；锁二次生成逐字节一致。
    actual_digests_ok = True
    if isinstance(root_sources, dict):
        for rel, digest in root_sources.items():
            source_path = project / rel
            if not source_path.is_file():
                actual_digests_ok = False
                break
            expected = "sha256:" + hashlib.sha256(source_path.read_bytes()).hexdigest()
            if digest != expected:
                actual_digests_ok = False
                break
    if lock_path.exists():
        lock_path.unlink()
    second = run_cmd([sun, "lock"], cwd=project, timeout=120)
    second_text = lock_path.read_text(encoding="utf-8") if lock_path.is_file() else ""
    reporter.check(
        second.returncode == 0
        and second_text == lock_text
        and actual_digests_ok,
        "sun lock 摘要校验与重复生成字节一致",
        (
            f"二次生成 {detail_of(second)} 字节一致={second_text == lock_text} "
            f"摘要对应={actual_digests_ok}"
        ),
    )

    check_locked = run_cmd([sun, "lock", "--locked"], cwd=project, timeout=120)
    reporter.check(
        check_locked.returncode == 0,
        "sun lock --locked 锁匹配通过",
        f"实际 {detail_of(check_locked)}",
    )

    # 缺失锁文件时 --locked 报 SJ4xxx 且退出码 3。
    if lock_path.exists():
        lock_path.unlink()
    missing_locked = run_cmd(
        [sun, "lock", "--locked"], cwd=project, timeout=120
    )
    missing_diags = parse_diagnostics(missing_locked)
    reporter.check(
        missing_locked.returncode == 3
        and any(str(d.get("code", "")).startswith("SJ4") for d in missing_diags),
        "锁文件缺失 --locked 报 SJ4 退出码 3",
        f"实际 {detail_of(missing_locked)}",
    )

    # 重新生成后篡改锁内容，锁校验与构建 --locked 均失败。
    run_cmd([sun, "lock"], cwd=project, timeout=120)
    if lock_path.is_file():
        lock_obj = json.loads(lock_path.read_text(encoding="utf-8"))
        if isinstance(lock_obj.get("modules"), list) and lock_obj["modules"]:
            for item in lock_obj["modules"]:
                if isinstance(item, dict) and item.get("name") == "锁工程":
                    item["version"] = "9.9.9"
                    break
        lock_path.write_text(
            json.dumps(lock_obj, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    tampered_lock = run_cmd([sun, "lock", "--locked"], cwd=project, timeout=120)
    tampered_diags = parse_diagnostics(tampered_lock)
    tampered_build = run_cmd(
        [
            sun,
            "build",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
            "--locked",
        ],
        cwd=project,
        timeout=120,
    )
    tampered_build_diags = parse_diagnostics(tampered_build)
    reporter.check(
        tampered_lock.returncode == 3
        and any(str(d.get("code", "")).startswith("SJ4") for d in tampered_diags)
        and tampered_build.returncode == 3
        and any(
            str(d.get("code", "")).startswith("SJ4")
            for d in tampered_build_diags
        ),
        "sun.lock 不一致时 --locked 报 SJ4 退出码 3",
        (
            f"lock={detail_of(tampered_lock)} build={detail_of(tampered_build)}"
        ),
    )

    # 源码内容变化导致摘要不一致时 --locked 也拒绝。
    run_cmd([sun, "lock"], cwd=project, timeout=120)
    main_file = project / "src" / "main.sun"
    main_file.write_text(
        main_file.read_text(encoding="utf-8") + "\n", encoding="utf-8"
    )
    source_mismatch = run_cmd([sun, "lock", "--locked"], cwd=project, timeout=120)
    source_diags = parse_diagnostics(source_mismatch)
    reporter.check(
        source_mismatch.returncode == 3
        and any(str(d.get("code", "")).startswith("SJ4") for d in source_diags),
        "源文件摘要变化时 --locked 报 SJ4 退出码 3",
        f"实际 {detail_of(source_mismatch)}",
    )
