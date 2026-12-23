"""工程树与元数据查询。"""

from __future__ import annotations

import json
from pathlib import Path

from 辅助 import (
    Reporter,
    decode,
    detail_of,
    package_manifest,
    run_cmd,
    write_file,
    write_library_project,
)

from .夹具 import pick


def _test_tree_and_metadata(reporter: Reporter, sun: Path, work: Path) -> None:
    dep_a = write_library_project(work / "图依赖甲", "图依赖甲")
    dep_b = write_library_project(work / "图依赖乙", "图依赖乙")
    project = work / "图与元数据工程"
    if project.exists():
        shutil.rmtree(project)
    write_file(
        project / "sun.mod",
        "# 元数据模块\n"
        "[模块]\n"
        '名称 = "图与元数据工程"\n'
        '版本 = "0.2.0"\n'
        '许可证 = "Apache-2.0"\n'
        '描述 = "图与元数据测试"\n'
        "\n"
        "[依赖.图依赖乙]\n"
        '路径 = "../图依赖乙"\n'
        "\n"
        "[依赖.图依赖甲]\n"
        '路径 = "../图依赖甲"\n'
        "\n"
        "[配置.基档]\n"
        "优化 = 1\n"
        "调试信息 = 真\n"
        '后端 = "原生"\n'
        '目标 = "linux-x86_64"\n'
        "\n"
        "[配置.子档]\n"
        '继承 = "基档"\n'
        '目标 = "windows-x86_64"\n',
    )
    write_file(
        project / "src" / "sun.pkg",
        package_manifest("可执行", imports={"图依赖甲": "甲工具"}),
    )
    write_file(project / "src" / "main.sun", "#语言 中文\n输出“图工程”。\n")

    tree_text = run_cmd([sun, "tree"], cwd=project, timeout=120)
    tree_json_cmd = run_cmd([sun, "tree", "--json"], cwd=project, timeout=120)
    try:
        tree = json.loads(decode(tree_json_cmd.stdout))
    except json.JSONDecodeError:
        tree = {}
    tree_modules = tree.get("modules") if isinstance(tree.get("modules"), list) else []
    tree_module_names = [
        m.get("name") for m in tree_modules if isinstance(m, dict)
    ]
    tree_edges = tree.get("edges") if isinstance(tree.get("edges"), list) else []
    edge_keys = [
        (str(e.get("from", "")), str(e.get("to", "")), str(e.get("kind", "")))
        for e in tree_edges
        if isinstance(e, dict)
    ]
    root_tree = next(
        (
            m
            for m in tree_modules
            if isinstance(m, dict) and m.get("name") == "图与元数据工程"
        ),
        {},
    )
    root_tree_deps = (
        root_tree.get("dependencies")
        if isinstance(root_tree, dict)
        and isinstance(root_tree.get("dependencies"), list)
        else []
    )
    root_tree_pkgs = (
        root_tree.get("packages")
        if isinstance(root_tree, dict) and isinstance(root_tree.get("packages"), list)
        else []
    )
    pkg_entries_sorted = root_tree_pkgs == sorted(
        root_tree_pkgs, key=lambda p: str(p.get("path", ""))
    )
    reporter.check(
        tree_text.returncode == 0
        and "图与元数据工程" in decode(tree_text.stdout)
        and tree_json_cmd.returncode == 0
        and tree.get("schemaVersion") == "1"
        and tree.get("root") == "."
        and tree_module_names == sorted(tree_module_names)
        and "图与元数据工程" in tree_module_names
        and root_tree_deps == sorted(["图依赖甲", "图依赖乙"])
        and all(
            isinstance(p.get("dependencies"), list)
            and p.get("dependencies") == sorted(p.get("dependencies"))
            for p in root_tree_pkgs
            if isinstance(p, dict)
        )
        and pkg_entries_sorted
        and edge_keys == sorted(edge_keys)
        and any(
            e.get("from") == "图与元数据工程"
            and e.get("to") == "图依赖甲"
            and e.get("kind") == "模块依赖"
            for e in tree_edges
            if isinstance(e, dict)
        ),
        "sun tree 与 sun tree --json 依赖图",
        (
            f"text={detail_of(tree_text)} json={detail_of(tree_json_cmd)} "
            f"tree={decode(tree_json_cmd.stdout)[:900]!r}"
        ),
    )

    meta_cmd = run_cmd([sun, "metadata", "--json"], cwd=project, timeout=120)
    meta_cmd_2 = run_cmd([sun, "metadata", "--json"], cwd=project, timeout=120)
    try:
        meta = json.loads(decode(meta_cmd.stdout))
    except json.JSONDecodeError:
        meta = {}
    meta_text = run_cmd([sun, "metadata"], cwd=project, timeout=120)
    profile_meta = run_cmd(
        [sun, "metadata", "--profile", "子档", "--json"],
        cwd=project,
        timeout=120,
    )
    try:
        profile_obj = json.loads(decode(profile_meta.stdout))
    except json.JSONDecodeError:
        profile_obj = {}
    profile_profiles = (
        profile_obj.get("profiles")
        if isinstance(profile_obj.get("profiles"), dict)
        else {}
    )
    profile_active = (
        profile_profiles.get("active")
        if isinstance(profile_profiles.get("active"), dict)
        else {}
    )
    deps = meta.get("dependencies") if isinstance(meta.get("dependencies"), list) else []
    dep_names = [d.get("name") for d in deps if isinstance(d, dict)]
    packages = meta.get("packages") if isinstance(meta.get("packages"), list) else []
    graph = meta.get("packageGraph")
    graph_items = graph if isinstance(graph, list) else []
    graph_keys = [
        (str(e.get("from", "")), str(e.get("to", "")), str(e.get("kind", "")))
        for e in graph_items
        if isinstance(e, dict)
    ]
    module_obj = meta.get("module") if isinstance(meta.get("module"), dict) else {}
    profiles_obj = meta.get("profiles") if isinstance(meta.get("profiles"), dict) else {}
    active = (
        profiles_obj.get("active")
        if isinstance(profiles_obj.get("active"), dict)
        else {}
    )
    reporter.check(
        meta_cmd.returncode == 0
        and meta_cmd_2.returncode == 0
        and decode(meta_cmd.stdout) == decode(meta_cmd_2.stdout)
        and meta.get("schemaVersion") == "1"
        and module_obj.get("name") == "图与元数据工程"
        and module_obj.get("version") == "0.2.0"
        and module_obj.get("license") == "Apache-2.0"
        and module_obj.get("description") == "图与元数据测试"
        and dep_names == sorted(["图依赖甲", "图依赖乙"])
        and all(
            isinstance(d, dict)
            and isinstance(d.get("features"), list)
            and isinstance(d.get("sources"), dict)
            and isinstance(d.get("requiredPackages"), list)
            for d in deps
        )
        and isinstance(packages, list)
        and packages
        and all(
            isinstance(p, dict)
            and "path" in p
            and "type" in p
            and isinstance(p.get("imports"), dict)
            and "dependencies" in p
            for p in packages
        )
        and isinstance(graph, list)
        and graph_keys == sorted(graph_keys)
        and isinstance(meta.get("lock"), dict)
        and profiles_obj.get("selected") == "debug"
        and isinstance(profiles_obj.get("definitions"), (dict, list))
        and isinstance(active, dict)
        and str(meta.get("target", "")).find("-") >= 0
        and isinstance(meta.get("backend"), dict)
        and str(meta.get("backend", {}).get("id", ""))
        and meta_text.returncode == 0
        and "图与元数据工程" in decode(meta_text.stdout)
        and profile_meta.returncode == 0
        and profile_profiles.get("selected") == "子档"
        and pick(profile_active, "优化", "optimization", "optLevel") == 1
        and pick(profile_active, "调试信息", "debugInfo", "debug") is True
        and pick(profile_active, "后端", "backend", "backendId") == "原生"
        and pick(profile_active, "目标", "target") == "windows-x86_64",
        "sun metadata --json 字段、排序与配置档继承",
        (
            f"meta={detail_of(meta_cmd)} text={detail_of(meta_text)} "
            f"json={decode(meta_cmd.stdout)[:1200]!r}"
        ),
    )
