#!/usr/bin/env python3
"""包管理与 MoonBit 生态解析集成套件。

覆盖：moon.mod / moon.work / moon.pkg 解析与旧格式快速失败、`.mooncakes`
模块根解析（含嵌套传递依赖）、工作区成员解析、`sun tree --json` 的注册表
依赖输出，以及 `fetch --frozen` 与 `add`/`remove` 的参数与清单诊断。
所有用例都不访问网络；需要官方 moon 的用例只使用 `--frozen` 等离线路径。
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
from functools import partial
from pathlib import Path

from 辅助 import (
    Reporter,
    并发执行,
    WorkDir,
    decode,
    detail_of,
    parse_diagnostics,
    resolve_sun,
    run_cmd,
    write_file,
)

MOON_HOME = None


def _moon_mod(name: str, deps: list[str], source: str = "src") -> str:
    lines = [f'name = "{name}"', "", 'version = "0.1.0"', ""]
    if deps:
        lines.append("import {")
        lines.extend(f'  "{dep}",' for dep in deps)
        lines.append("}")
        lines.append("")
    lines.append(f'source = "{source}"')
    lines.append("")
    return "\n".join(lines)


def _write_vendored_module(project: Path, module: str, packages: list[str]) -> None:
    """在工作区 `.mooncakes/<所有者>/<模块>` 下写入一个本地注册表模块。"""
    owner, name = module.split("/", 1)
    base = project / ".mooncakes" / owner / name
    write_file(
        base / "moon.mod",
        f'name = "{module}"\n\nversion = "0.1.0"\n\nsource = "."\n',
    )
    for package in packages:
        write_file(base / package / "moon.pkg", "")
        write_file(
            base / package / "lib.mbt",
            f"pub fn {package}_值() -> Int {{ 1 }}\n",
        )


def _write_project(root: Path, name: str, deps: list[str], imports: list[str]) -> None:
    write_file(root / "moon.mod", _moon_mod(name, deps))
    write_file(root / "sun.mod", f'[模块]\n名称 = "{name}"\n版本 = "0.1.0"\n')
    body = ["[包]", '类型 = "可执行"']
    if imports:
        body.extend(["", "[导入]"])
        body.extend(f'"{path}" = "{alias}"' for path, alias in imports)
    write_file(root / "src" / "sun.pkg", "\n".join(body) + "\n")
    write_file(root / "src" / "main.sun", "#语言 中文\n输出“甲”。\n")


def _test_tree_json_registry(reporter: Reporter, sun: Path, work: Path) -> None:
    project = work / "注册表树"
    _write_vendored_module(project, "moonbitlang/demo", ["tool"])
    _write_project(
        project,
        "acme/demo",
        ["moonbitlang/demo@0.1.0"],
        [("moonbitlang/demo/tool", "tool")],
    )
    completed = run_cmd([sun, "tree", "--json"], cwd=project, timeout=120)
    try:
        tree = json.loads(decode(completed.stdout))
    except json.JSONDecodeError:
        tree = {}
    edges = tree.get("edges") if isinstance(tree.get("edges"), list) else []
    modules = tree.get("modules") if isinstance(tree.get("modules"), list) else []
    reporter.check(
        completed.returncode == 0
        and tree.get("schemaVersion") == "1"
        and any(
            e.get("from") == "acme/demo"
            and e.get("to") == "moonbitlang/demo"
            and e.get("kind") == "注册表依赖"
            for e in edges
            if isinstance(e, dict)
        )
        and any(
            isinstance(m, dict)
            and m.get("name") == "acme/demo"
            and "moonbitlang/demo" in (m.get("dependencies") or [])
            for m in modules
        ),
        "sun tree --json 输出注册表依赖边",
        f"实际 {detail_of(completed)} tree={tree!r}",
    )
    text = run_cmd([sun, "tree"], cwd=project, timeout=120)
    reporter.check(
        text.returncode == 0
        and "moonbitlang/demo@0.1.0" in decode(text.stdout)
        and "已安装" in decode(text.stdout),
        "sun tree 文本列出注册表依赖安装状态",
        f"实际 {detail_of(text)} 输出={decode(text.stdout)[:400]!r}",
    )


def _test_manifest_failures(reporter: Reporter, sun: Path, work: Path) -> None:
    legacy = work / "旧版清单"
    write_file(
        legacy / "moon.mod.json",
        '{"name": "acme/legacy", "version": "0.1.0"}\n',
    )
    write_file(legacy / "src" / "main.sun", "#语言 中文\n输出“甲”。\n")
    legacy_run = run_cmd([sun, "tree"], cwd=legacy, timeout=120)
    legacy_diags = parse_diagnostics(legacy_run)
    reporter.check(
        legacy_run.returncode == 3
        and any(
            d.get("code") == "SJ1000" and "moon.mod" in str(d.get("message", ""))
            for d in legacy_diags
        ),
        "旧版 moon.mod.json 快速失败并提示迁移",
        f"实际 {detail_of(legacy_run)} 诊断={legacy_diags}",
    )

    for label, text, expected in [
        ("缺少版本", 'name = "acme/app"\nimport {\n  "moonbitlang/x",\n}\n', "缺少版本"),
        ("重复依赖", 'name = "acme/app"\nimport {\n  "a/b@0.1.0",\n  "a/b@0.2.0",\n}\n', "重复"),
        ("旧 deps 字段", 'name = "acme/app"\ndeps = {}\n', "deps"),
        ("调用式配置", 'name = "acme/app"\noptions(deps: {})\n', "options"),
        ("本地路径依赖", 'name = "acme/app"\nimport {\n  "../本地@0.1.0",\n}\n', "本地路径"),
    ]:
        malformed = work / f"畸形_{label}"
        write_file(malformed / "moon.mod", text)
        write_file(malformed / "src" / "main.sun", "#语言 中文\n输出“甲”。\n")
        completed = run_cmd([sun, "tree"], cwd=malformed, timeout=120)
        diags = parse_diagnostics(completed)
        reporter.check(
            completed.returncode == 3
            and any(
                str(d.get("code", "")).startswith("SJ10")
                and expected in str(d.get("message", ""))
                for d in diags
            ),
            f"畸形 moon.mod（{label}）快速失败",
            f"实际 {detail_of(completed)} 诊断={diags}",
        )


def _test_workspace_and_nested(reporter: Reporter, sun: Path, work: Path) -> None:
    workspace = work / "MoonBit工作区"
    write_file(workspace / "moon.work", 'members = [\n  ".",\n  "库成员",\n]\n')
    # 仅 moon.mod（无 sun.mod）才能使用 moon.work 的工作区成员解析。
    write_file(
        workspace / "moon.mod",
        'name = "acme/demo"\n\nversion = "0.1.0"\n\nsource = "src"\n',
    )
    write_file(
        workspace / "src" / "moon.pkg",
        'import {\n  "moonbitlang/工作区库/tool" @tool,\n}\n',
    )
    write_file(workspace / "src" / "main.mbt", "fn main {\n  println(@tool.求和())\n}\n")
    member = workspace / "库成员"
    write_file(
        member / "moon.mod",
        'name = "moonbitlang/工作区库"\n\nversion = "0.1.0"\n\nsource = "."\n',
    )
    write_file(member / "tool" / "moon.pkg", "")
    write_file(member / "tool" / "lib.mbt", "pub fn 求和() -> Int { 1 }\n")
    completed = run_cmd([sun, "check"], cwd=workspace, timeout=180)
    reporter.check(
        completed.returncode == 0,
        "moon.work 成员包按工作区语义解析并通过检查",
        f"实际 {detail_of(completed)}",
    )


def _test_nested_caches(reporter: Reporter, sun: Path, work: Path) -> None:
    nested = work / "嵌套依赖"
    _write_vendored_module(nested, "moonbitlang/outer", ["api"])
    _write_vendored_module(nested, "moonbitlang/inner", ["util"])
    write_file(
        nested / ".mooncakes" / "moonbitlang" / "outer" / "moon.mod",
        'name = "moonbitlang/outer"\n\nversion = "0.1.0"\n\nsource = "."\n'
        '\nimport {\n  "moonbitlang/inner@0.1.0",\n}\n',
    )
    # 外层模块自带嵌套 .mooncakes，模拟传递依赖安装到子目录的布局。
    shutil.copytree(
        nested / ".mooncakes" / "moonbitlang" / "inner",
        nested / ".mooncakes" / "moonbitlang" / "outer" / ".mooncakes"
        / "moonbitlang" / "inner",
    )
    shutil.rmtree(nested / ".mooncakes" / "moonbitlang" / "inner")
    _write_project(
        nested,
        "acme/nested",
        ["moonbitlang/outer@0.1.0"],
        [("moonbitlang/outer/api", "api"), ("moonbitlang/inner/util", "util")],
    )
    nested_run = run_cmd([sun, "check"], cwd=nested, timeout=180)
    reporter.check(
        nested_run.returncode == 0,
        "嵌套 .mooncakes 中的传递依赖可被解析",
        f"实际 {detail_of(nested_run)}",
    )


def _test_cli_commands(reporter: Reporter, sun: Path, work: Path) -> None:
    project = work / "命令工程"
    _write_project(project, "acme/cmd", ["moonbitlang/absent@0.1.0"], [])
    original = (project / "moon.mod").read_text(encoding="utf-8")

    bad_add = run_cmd([sun, "add", "../本地模块"], cwd=project, timeout=120)
    reporter.check(
        bad_add.returncode != 0
        and (project / "moon.mod").read_text(encoding="utf-8") == original,
        "sun add 拒绝本地路径形式的注册表参数且不改写清单",
        f"实际 {detail_of(bad_add)}",
    )

    missing_remove = run_cmd([sun, "remove", "moonbitlang/none"], cwd=project, timeout=120)
    missing_diags = parse_diagnostics(missing_remove)
    reporter.check(
        missing_remove.returncode != 0
        and any("不存在" in str(d.get("message", "")) for d in missing_diags),
        "sun remove 报告不存在的依赖",
        f"实际 {detail_of(missing_remove)} 诊断={missing_diags}",
    )

    offline_update = run_cmd([sun, "update", "--offline"], cwd=project, timeout=120)
    reporter.check(
        offline_update.returncode != 0,
        "sun update 拒绝 --offline",
        f"实际 {detail_of(offline_update)}",
    )

    frozen = run_cmd([sun, "fetch", "--frozen"], cwd=project, timeout=180)
    reporter.check(
        frozen.returncode != 0,
        "sun fetch --frozen 在缺少依赖时失败",
        f"实际 {detail_of(frozen)}",
    )

    clean_add = run_cmd([sun, "add", "moonbitlang/不存在@0.1.0"], cwd=project, timeout=180)
    reporter.check(
        clean_add.returncode != 0 or (project / "moon.mod").read_text(encoding="utf-8") != original,
        "sun add 注册表依赖会写入清单或给出失败诊断",
        f"实际 {detail_of(clean_add)}",
    )



def _registry_home(work: Path, module: str, version: str, archive: bytes) -> Path:
    """构造一个离线注册表主页：索引记录校验和，缓存保存归档。"""
    home = work / "离线注册表主页"
    if home.exists():
        shutil.rmtree(home)
    owner, name = module.split("/", 1)
    index = home / "registry" / "index" / "user" / owner / (name + ".index")
    cache = home / "registry" / "cache" / owner / name / f"{version}.zip"
    index.parent.mkdir(parents=True, exist_ok=True)
    cache.parent.mkdir(parents=True, exist_ok=True)
    checksum = hashlib.sha256(archive).hexdigest()
    write_file(
        index,
        json.dumps(
            {
                "name": module,
                "version": version,
                "checksum": checksum,
                "deps": {"moonbitlang/demo": "0.1.0"},
            },
            ensure_ascii=False,
        )
        + "\n",
    )
    cache.write_bytes(archive)
    return home


def _test_offline_frozen_checksum(reporter: Reporter, sun: Path, work: Path) -> None:
    project = work / "离线冻结工程"
    _write_vendored_module(project, "acme/dep", ["lib"])
    _write_project(project, "acme/frozen", ["acme/dep@0.1.0"], [])
    home = _registry_home(work, "acme/dep", "0.1.0", b"fake archive bytes")
    env = {"MOON_HOME": str(home)}
    verified = run_cmd([sun, "fetch", "--frozen"], cwd=project, env=env, timeout=120)
    reporter.check(
        verified.returncode == 0 and "acme/dep@0.1.0" in decode(verified.stdout),
        "sun fetch --frozen 在本地缓存与校验和一致时通过",
        f"实际 {detail_of(verified)}",
    )
    cache = home / "registry" / "cache" / "acme" / "dep" / "0.1.0.zip"
    cache.write_bytes(b"tampered archive bytes")
    mismatch = run_cmd([sun, "fetch", "--frozen"], cwd=project, env=env, timeout=120)
    diags = parse_diagnostics(mismatch)
    reporter.check(
        mismatch.returncode != 0
        and any("校验和不一致" in str(d.get("message", "")) for d in diags),
        "sun fetch --frozen 在缓存归档校验和不一致时失败",
        f"实际 {detail_of(mismatch)} 诊断={diags}",
    )
    offline = run_cmd([sun, "fetch", "--offline"], cwd=project, env=env, timeout=120)
    reporter.check(
        offline.returncode != 0,
        "sun fetch --offline 在缓存被篡改后失败",
        f"实际 {detail_of(offline)}",
    )


def _test_local_dependency_add_remove(reporter: Reporter, sun: Path, work: Path) -> None:
    project = work / "本地依赖工程"
    _write_project(project, "acme/local", [], [])
    library = work / "本地库"
    write_file(
        library / "sun.mod",
        '[模块]\n名称 = "本地库"\n版本 = "0.1.0"\n源目录 = "src"\n',
    )
    write_file(library / "src" / "sun.pkg", '[包]\n类型 = "库"\n')
    write_file(library / "src" / "lib.sun", "#语言 中文\n本模块公开值。\n")
    added = run_cmd([sun, "add", "工具库", "../本地库"], cwd=project, timeout=120)
    manifest = (project / "sun.mod").read_text(encoding="utf-8")
    reporter.check(
        added.returncode == 0
        and "[依赖.工具库]" in manifest
        and '路径 = "../本地库"' in manifest,
        "sun add <名称> <路径> 写入 sun.mod 本地依赖",
        f"实际 {detail_of(added)} 清单={manifest!r}",
    )
    duplicate = run_cmd([sun, "add", "工具库", "../本地库"], cwd=project, timeout=120)
    reporter.check(
        duplicate.returncode != 0,
        "sun add 拒绝重复声明同名本地依赖",
        f"实际 {detail_of(duplicate)}",
    )
    removed = run_cmd([sun, "remove", "工具库"], cwd=project, timeout=120)
    manifest_after = (project / "sun.mod").read_text(encoding="utf-8")
    reporter.check(
        removed.returncode == 0 and "[依赖.工具库]" not in manifest_after,
        "sun remove 移除 sun.mod 本地依赖",
        f"实际 {detail_of(removed)} 清单={manifest_after!r}",
    )


def _test_deterministic_tree(reporter: Reporter, sun: Path, work: Path) -> None:
    project = work / "确定性树"
    for module, package in [
        ("moonbitlang/乙", "工具"),
        ("moonbitlang/甲", "工具"),
    ]:
        _write_vendored_module(project, module, [package])
    _write_project(
        project,
        "acme/order",
        ["moonbitlang/乙@0.1.0", "moonbitlang/甲@0.1.0"],
        [
            ("moonbitlang/乙/工具", "乙工具"),
            ("moonbitlang/甲/工具", "甲工具"),
        ],
    )
    first = run_cmd([sun, "tree", "--json"], cwd=project, timeout=120)
    second = run_cmd([sun, "tree", "--json"], cwd=project, timeout=120)
    try:
        tree = json.loads(decode(first.stdout))
    except json.JSONDecodeError:
        tree = {}
    edges = tree.get("edges") if isinstance(tree.get("edges"), list) else []
    keys = [
        (str(e.get("from")), str(e.get("to")), str(e.get("kind")))
        for e in edges
        if isinstance(e, dict)
    ]
    reporter.check(
        first.returncode == 0
        and decode(first.stdout) == decode(second.stdout)
        and keys == sorted(keys),
        "sun tree --json 输出确定且边按字典序排列",
        f"实际 rc={first.returncode} 相同={decode(first.stdout) == decode(second.stdout)} 边={keys}",
    )


def _test_network_gated(reporter: Reporter, sun: Path, work: Path) -> None:
    if os.environ.get("SUNLOT_NETWORK") != "1":
        print("[SKIP] 网络门控用例（设置 SUNLOT_NETWORK=1 启用）")
        return
    project = work / "网络工程"
    write_file(
        project / "moon.mod",
        'name = "acme/net"\n\nversion = "0.1.0"\n\nimport {\n  "moonbitlang/x@0.5.10",\n}\n\nsource = "src"\n',
    )
    write_file(project / "src" / "moon.pkg", "")
    write_file(project / "src" / "lib.mbt", "pub fn ok() -> Int { 1 }\n")
    fetched = run_cmd([sun, "fetch"], cwd=project, timeout=600)
    installed = project / ".mooncakes" / "moonbitlang" / "x" / "moon.mod"
    reporter.check(
        fetched.returncode == 0 and installed.is_file(),
        "sun fetch 在线下载官方注册表模块并校验",
        f"实际 {detail_of(fetched)} 安装={installed.is_file()}",
    )

def run(reporter: Reporter, sun: Path, work: Path) -> None:
    tasks = [
        partial(_test_tree_json_registry, sun=sun, work=work),
        partial(_test_manifest_failures, sun=sun, work=work),
        partial(_test_workspace_and_nested, sun=sun, work=work),
        partial(_test_nested_caches, sun=sun, work=work),
        partial(_test_cli_commands, sun=sun, work=work),
        partial(_test_offline_frozen_checksum, sun=sun, work=work),
        partial(_test_local_dependency_add_remove, sun=sun, work=work),
        partial(_test_deterministic_tree, sun=sun, work=work),
        partial(_test_network_gated, sun=sun, work=work),
    ]
    并发执行(reporter, tasks)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("包管理与生态解析")
    with WorkDir("pkgmgr") as work:
        run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
