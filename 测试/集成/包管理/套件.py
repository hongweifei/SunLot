#!/usr/bin/env python3
"""包管理与 MoonBit 生态解析集成套件。

覆盖：moon.mod / moon.work / moon.pkg 解析与旧格式快速失败、`.mooncakes`
模块根解析（含嵌套传递依赖）、工作区成员解析、`sun tree --json` 的注册表
依赖输出，以及 `fetch --frozen` 与 `add`/`remove` 的参数与清单诊断。
所有用例都不访问网络；需要官方 moon 的用例只使用 `--frozen` 等离线路径。
"""

from __future__ import annotations

import hashlib
import io
import json
import os
import shutil
import threading
import zipfile
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlparse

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
                "deps": {},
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


def _extended_path(path: Path) -> str:
    """为 Windows 超长路径生成扩展长度前缀形式，供测试检查与清理。"""
    text = str(path)
    if os.name == "nt" and len(text) >= 240 and not text.startswith("\\\\?\\"):
        if len(text) >= 2 and text[1] == ":":
            return "\\\\?\\" + text.replace("/", "\\")
    return text


def _long_exists(path: Path) -> bool:
    return os.path.exists(_extended_path(path))


def _remove_long_tree(path: Path) -> None:
    shutil.rmtree(_extended_path(path), ignore_errors=True)


def _registry_zip(
    module: str,
    version: str,
    *,
    deps: dict[str, str] | None = None,
    manifest_name: str | None = None,
) -> bytes:
    """构造符合 MoonBit 模块布局的注册表归档。"""
    import_lines = ""
    if deps:
        import_lines = (
            "import {\n"
            + "".join(f'  "{name}@{dep_version}",\n' for name, dep_version in deps.items())
            + "}\n\n"
        )
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr(
            "moon.mod",
            f'name = "{manifest_name or module}"\n\n'
            f'version = "{version}"\n\n{import_lines}source = "."\n',
        )
        archive.writestr("lib/moon.pkg", "")
        archive.writestr("lib/lib.mbt", "pub fn 值() -> Int { 1 }\n")
    return buffer.getvalue()


class _LocalRegistry:
    """线程内本地 HTTP 注册表，支持元数据、302 归档重定向与请求记录。"""

    def __init__(self, releases: dict[str, dict[str, dict]]):
        # releases: module -> version -> {"deps": dict, "archive": bytes,
        # "checksum": str, "manifest_name": str?}
        self.releases = releases
        self.requests: list[str] = []
        registry = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *_args) -> None:
                pass

            def _send(self, code: int, body: bytes = b"", headers: dict[str, str] | None = None) -> None:
                self.send_response(code)
                self.send_header("Content-Length", str(len(body)))
                for key, value in (headers or {}).items():
                    self.send_header(key, value)
                self.end_headers()
                if body:
                    self.wfile.write(body)

            def do_GET(self) -> None:  # noqa: N802
                parsed = urlparse(self.path)
                registry.requests.append(self.path)
                path = unquote(parsed.path)
                if path.startswith("/api/v0/registry/modules/"):
                    rest = path[len("/api/v0/registry/modules/") :]
                    parts = rest.split("/")
                    if len(parts) < 2:
                        self._send(404)
                        return
                    module = parts[0] + "/" + parts[1]
                    versions = registry.releases.get(module)
                    if not versions:
                        self._send(404)
                        return
                    query = parse_qs(parsed.query)
                    requested = query.get("version", [None])[0]
                    if requested is None:
                        version = sorted(versions)[-1]
                    else:
                        version = requested
                    release = versions.get(version)
                    if release is None:
                        self._send(404)
                        return
                    payload = json.dumps(
                        {
                            "module": module,
                            "visibility": "PUBLIC",
                            "version": version,
                            "deps": release.get("deps", {}),
                            "checksum": release.get("checksum")
                            or hashlib.sha256(release["archive"]).hexdigest(),
                            "yanked": False,
                        },
                        ensure_ascii=False,
                    ).encode("utf-8")
                    self._send(
                        200,
                        payload,
                        {"Content-Type": "application/json; charset=utf-8"},
                    )
                    return
                if path.startswith("/user/") and path.endswith(".zip"):
                    inner = path[len("/user/") : -4]
                    parts = inner.split("/")
                    if len(parts) < 3:
                        self._send(404)
                        return
                    owner, name, version = parts[0], parts[1], parts[2]
                    module = owner + "/" + name
                    if version not in registry.releases.get(module, {}):
                        self._send(404)
                        return
                    location = f"/cdn/{owner}/{name}-{version}.zip"
                    self._send(302, headers={"Location": location})
                    return
                if path.startswith("/cdn/") and path.endswith(".zip"):
                    inner = path[len("/cdn/") : -4]
                    stem = inner.rsplit("-", 1)
                    if len(stem) != 2:
                        self._send(404)
                        return
                    owner_name, version = stem
                    owner, _, name = owner_name.partition("/")
                    module = owner + "/" + name
                    release = registry.releases.get(module, {}).get(version)
                    if release is None:
                        self._send(404)
                        return
                    self._send(200, release["archive"])
                    return
                self._send(404)

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        self.thread = threading.Thread(
            target=self.server.serve_forever, daemon=True
        )

    @property
    def base_url(self) -> str:
        return f"http://127.0.0.1:{self.server.server_address[1]}"

    def __enter__(self) -> "_LocalRegistry":
        self.thread.start()
        return self

    def __exit__(self, *_exc) -> None:
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)


def _registry_release(
    module: str,
    version: str,
    *,
    deps: dict[str, str] | None = None,
    manifest_name: str | None = None,
    checksum: str | None = None,
) -> dict:
    archive = _registry_zip(
        module, version, deps=deps, manifest_name=manifest_name
    )
    return {
        "deps": deps or {},
        "archive": archive,
        "checksum": checksum or hashlib.sha256(archive).hexdigest(),
    }


def _write_registry_config(home: Path, base: str) -> None:
    write_file(
        home / "config.json",
        json.dumps(
            {"api": base, "download": base, "index": base + "/git/index"},
            ensure_ascii=False,
        )
        + "\n",
    )


def _clean_env(home: Path, *, moon_home: str | None = None) -> dict[str, str]:
    """构造隔离环境：覆盖 HOME/USERPROFILE，并按需设置或移除 MOON_HOME。"""
    env = {"HOME": str(home), "USERPROFILE": str(home)}
    if moon_home is not None:
        env["MOON_HOME"] = moon_home
    return env


def _test_default_moon_core(reporter: Reporter, sun: Path, work: Path) -> None:
    project = work / "默认主目录工程"
    write_file(
        project / "sun.mod",
        '[模块]\n名称 = "acme/default"\n版本 = "0.1.0"\n',
    )
    write_file(project / "src" / "sun.pkg", '[包]\n类型 = "可执行"\n')
    write_file(project / "src" / "main.sun", "#语言 中文\n输出“你好”。\n")

    home = work / "默认主目录"
    package_dir = home / ".moon" / "lib" / "core" / "builtin"
    write_file(package_dir / "moon.pkg", "")
    write_file(
        package_dir / "pkg.generated.mbti",
        '// Generated using `moon info`, DON\'T EDIT IT\n'
        'package "moonbitlang/core/builtin"\n',
    )
    env = _clean_env(home)
    built = run_cmd(
        [sun, "build"],
        cwd=project,
        env=env,
        env_unset={"MOON_HOME", "MOON_TOOLCHAIN_ROOT", "MOON_CORE_OVERRIDE"},
        timeout=180,
    )
    artifacts = sorted(project.rglob("*.exe"))
    output = ""
    run_code = -1
    if artifacts:
        ran = run_cmd([artifacts[0]], timeout=30)
        run_code = ran.returncode
        output = decode(ran.stdout)
    reporter.check(
        built.returncode == 0
        and len(artifacts) == 1
        and run_code == 0
        and output == "你好\n",
        "无 MOON_HOME 时默认主目录 ~/.moon/lib/core 构建并运行",
        f"构建={detail_of(built)} 产物={artifacts} 运行退出码={run_code} 输出={output!r}",
    )

    # 显式 MOON_HOME 带尾部斜杠也应解析成功。
    explicit = work / "显式主目录"
    write_file(explicit / "lib" / "core" / "builtin" / "moon.pkg", "")
    write_file(
        explicit / "lib" / "core" / "builtin" / "pkg.generated.mbti",
        '// Generated using `moon info`, DON\'T EDIT IT\n'
        'package "moonbitlang/core/builtin"\n',
    )
    shutil.rmtree(project / "_build", ignore_errors=True)
    explicit_built = run_cmd(
        [sun, "build"],
        cwd=project,
        env=_clean_env(work / "空主目录", moon_home=str(explicit) + os.sep),
        env_unset={"MOON_TOOLCHAIN_ROOT", "MOON_CORE_OVERRIDE"},
        timeout=180,
    )
    reporter.check(
        explicit_built.returncode == 0,
        "显式 MOON_HOME 含尾部斜杠时构建成功",
        f"实际 {detail_of(explicit_built)}",
    )

    # 核心库缺失时给出实际检查路径与修复建议。
    empty_home = work / "缺失核心主目录"
    empty_home.mkdir(parents=True, exist_ok=True)
    shutil.rmtree(project / "_build", ignore_errors=True)
    missing = run_cmd(
        [sun, "build"],
        cwd=project,
        env=_clean_env(empty_home),
        env_unset={"MOON_HOME", "MOON_TOOLCHAIN_ROOT", "MOON_CORE_OVERRIDE"},
        timeout=120,
    )
    diagnostics = parse_diagnostics(missing)
    messages = " ".join(str(item.get("message", "")) for item in diagnostics)
    expected_core = str(empty_home / ".moon" / "lib" / "core").replace("\\", "/")
    reporter.check(
        missing.returncode != 0
        and "moonbitlang/core/builtin" in messages
        and "未定位到 MoonBit 核心库目录 lib/core" in messages
        and expected_core in messages
        and "MOON_HOME" in messages,
        "核心库缺失诊断列出检查路径与 MOON_HOME 修复建议",
        f"实际 {detail_of(missing)} 诊断={diagnostics}",
    )


def _test_fake_moon_not_invoked(reporter: Reporter, sun: Path, work: Path) -> None:
    registry = _LocalRegistry(
        {"acme/demo": {"0.1.0": _registry_release("acme/demo", "0.1.0")}}
    )
    with registry:
        home = work / "假命令主目录"
        _write_registry_config(home, registry.base_url)
        project = work / "假命令工程"
        write_file(
            project / "moon.mod",
            'name = "acme/fake"\n\nversion = "0.1.0"\n\n'
            'import {\n  "acme/demo@0.1.0",\n}\n\nsource = "src"\n',
        )
        write_file(project / "src" / "moon.pkg", "")
        write_file(project / "src" / "lib.mbt", "pub fn ok() -> Int { 1 }\n")

        fake_bin = work / "假命令目录"
        marker = work / "假命令被调用.txt"
        for name in ("moon.cmd", "moon.bat"):
            write_file(
                fake_bin / name,
                f'@echo off\r\necho called > "{marker}"\r\nexit /b 1\r\n',
            )
        write_file(fake_bin / "moon.exe", "not an executable")
        env = _clean_env(home, moon_home=str(home))
        env["PATH"] = str(fake_bin) + os.pathsep + os.environ.get("PATH", "")
        fetched = run_cmd([sun, "fetch"], cwd=project, env=env, timeout=120)
        reporter.check(
            fetched.returncode == 0
            and (project / ".mooncakes" / "acme" / "demo" / "moon.mod").is_file()
            and not marker.exists(),
            "包管理完整流程不调用 PATH 中的 fake moon",
            f"实际 {detail_of(fetched)} 假命令标记={marker.exists()}",
        )


def _test_local_http_registry_flow(
    reporter: Reporter, sun: Path, work: Path
) -> None:
    releases = {
        "acme/demo": {
            "0.1.0": _registry_release(
                "acme/demo", "0.1.0", deps={"acme/trans": "0.2.0"}
            ),
            "0.2.0": _registry_release("acme/demo", "0.2.0"),
        },
        "acme/trans": {
            "0.2.0": _registry_release("acme/trans", "0.2.0"),
        },
        "acme/new": {
            "0.1.0": _registry_release("acme/new", "0.1.0"),
        },
    }
    registry = _LocalRegistry(releases)
    with registry:
        home = work / "本地注册表主目录"
        _write_registry_config(home, registry.base_url)
        project = work / "本地注册表工程"
        write_file(
            project / "moon.mod",
            'name = "acme/app"\n\nversion = "0.1.0"\n\n'
            'import {\n  "acme/demo@0.1.0",\n}\n\nsource = "src"\n',
        )
        write_file(project / "src" / "moon.pkg", "")
        write_file(project / "src" / "lib.mbt", "pub fn ok() -> Int { 1 }\n")
        env = _clean_env(home, moon_home=str(home))

        fetched = run_cmd([sun, "fetch"], cwd=project, env=env, timeout=120)
        demo_mod = project / ".mooncakes" / "acme" / "demo" / "moon.mod"
        trans_mod = project / ".mooncakes" / "acme" / "trans" / "moon.mod"
        archive = home / "registry" / "cache" / "acme" / "demo" / "0.1.0.zip"
        trans_archive = home / "registry" / "cache" / "acme" / "trans" / "0.2.0.zip"
        meta_cache = home / "cache" / "registry"
        reporter.check(
            fetched.returncode == 0
            and demo_mod.is_file()
            and trans_mod.is_file()
            and archive.is_file()
            and trans_archive.is_file()
            and (project / ".mooncakes" / ".moon-lock").is_file()
            and (project / "sun.lock").is_file()
            and meta_cache.is_dir()
            and any("/user/acme/demo/0.1.0.zip" in item for item in registry.requests)
            and any("/cdn/acme/demo-0.1.0.zip" in item for item in registry.requests)
            and any("/user/acme/trans/0.2.0.zip" in item for item in registry.requests)
            and any("/cdn/acme/trans-0.2.0.zip" in item for item in registry.requests),
            "本地 HTTP 注册表 fetch 跟随 302、校验缓存并安装传递依赖",
            f"实际 {detail_of(fetched)} 请求={registry.requests} "
            f"安装={demo_mod.is_file()}/{trans_mod.is_file()}",
        )

        tree_text = run_cmd([sun, "tree"], cwd=project, env=env, timeout=120)
        tree_body = decode(tree_text.stdout)
        reporter.check(
            tree_text.returncode == 0
            and "acme/demo@0.1.0" in tree_body
            and "acme/trans@0.2.0" in tree_body
            and "已安装" in tree_body,
            "sun tree 展示注册表传递依赖、版本与安装状态",
            f"实际 {detail_of(tree_text)} 输出={tree_body[:500]!r}",
        )

        manifest_before = (project / "moon.mod").read_text(encoding="utf-8")
        updated = run_cmd([sun, "update"], cwd=project, env=env, timeout=120)
        reporter.check(
            updated.returncode == 0
            and "可更新到 0.2.0" in decode(updated.stdout)
            and (project / "moon.mod").read_text(encoding="utf-8")
            == manifest_before,
            "sun update 刷新元数据并报告可更新版本且不改写声明",
            f"实际 {detail_of(updated)} 输出={decode(updated.stdout)!r}",
        )

        # 锁文件与清单不一致时精确报 SJ4。
        manifest_original = (project / "moon.mod").read_text(encoding="utf-8")
        write_file(
            project / "moon.mod",
            manifest_original.replace("acme/demo@0.1.0", "acme/demo@0.2.0"),
        )
        mismatch = run_cmd(
            [sun, "lock", "--locked"], cwd=project, env=env, timeout=120
        )
        mismatch_diags = parse_diagnostics(mismatch)
        reporter.check(
            mismatch.returncode == 3
            and any(
                str(item.get("code", "")).startswith("SJ4")
                for item in mismatch_diags
            ),
            "清单与锁不一致时 sun lock --locked 报 SJ4",
            f"实际 {detail_of(mismatch)} 诊断={mismatch_diags}",
        )
        write_file(project / "moon.mod", manifest_original)

    # 服务器已停止：冻结模式只读本地缓存，仍应成功且不访问网络。
    frozen = run_cmd(
        [sun, "fetch", "--frozen"], cwd=project, env=env, timeout=120
    )
    reporter.check(
        frozen.returncode == 0,
        "服务器停止后 sun fetch --frozen 仅依赖本地缓存通过",
        f"实际 {detail_of(frozen)}",
    )
    archive.write_bytes(b"tampered")
    tampered = run_cmd(
        [sun, "fetch", "--frozen"], cwd=project, env=env, timeout=120
    )
    tampered_diags = parse_diagnostics(tampered)
    reporter.check(
        tampered.returncode != 0
        and any(
            "校验和不一致" in str(item.get("message", ""))
            for item in tampered_diags
        ),
        "冻结模式检测缓存归档校验和不一致",
        f"实际 {detail_of(tampered)} 诊断={tampered_diags}",
    )


def _test_offline_frozen_reject_network(
    reporter: Reporter, sun: Path, work: Path
) -> None:
    registry = _LocalRegistry(
        {"acme/demo": {"0.1.0": _registry_release("acme/demo", "0.1.0")}}
    )
    with registry:
        home = work / "离线拒绝主目录"
        _write_registry_config(home, registry.base_url)
        project = work / "离线拒绝工程"
        write_file(
            project / "moon.mod",
            'name = "acme/offline"\n\nversion = "0.1.0"\n\n'
            'import {\n  "acme/demo@0.1.0",\n}\n\nsource = "src"\n',
        )
        write_file(project / "src" / "moon.pkg", "")
        write_file(project / "src" / "lib.mbt", "pub fn ok() -> Int { 1 }\n")
        env = _clean_env(home, moon_home=str(home))
        before = len(registry.requests)
        offline = run_cmd(
            [sun, "fetch", "--offline"], cwd=project, env=env, timeout=120
        )
        frozen = run_cmd(
            [sun, "fetch", "--frozen"], cwd=project, env=env, timeout=120
        )
        after = len(registry.requests)
        reporter.check(
            offline.returncode != 0
            and frozen.returncode != 0
            and after == before,
            "离线与冻结模式在缺少本地缓存时拒绝网络访问",
            f"offline={detail_of(offline)} frozen={detail_of(frozen)} "
            f"请求数 {before}->{after}",
        )


def _test_checksum_and_install_rollback(
    reporter: Reporter, sun: Path, work: Path
) -> None:
    releases = {
        "acme/bad": {
            "0.1.0": _registry_release(
                "acme/bad", "0.1.0", checksum="0" * 64
            )
        },
        "acme/wrong": {
            "0.1.0": _registry_release(
                "acme/wrong", "0.1.0", manifest_name="acme/other"
            )
        },
    }
    registry = _LocalRegistry(releases)
    with registry:
        home = work / "回滚主目录"
        _write_registry_config(home, registry.base_url)
        env = _clean_env(home, moon_home=str(home))

        bad_project = work / "校验失败工程"
        write_file(
            bad_project / "moon.mod",
            'name = "acme/bad_app"\n\nversion = "0.1.0"\n\n'
            'import {\n  "acme/bad@0.1.0",\n}\n\nsource = "src"\n',
        )
        write_file(bad_project / "src" / "moon.pkg", "")
        write_file(bad_project / "src" / "lib.mbt", "pub fn ok() -> Int { 1 }\n")
        bad = run_cmd([sun, "fetch"], cwd=bad_project, env=env, timeout=120)
        bad_diags = parse_diagnostics(bad)
        bad_cache = home / "registry" / "cache" / "acme" / "bad" / "0.1.0.zip"
        bad_target = bad_project / ".mooncakes" / "acme" / "bad"
        reporter.check(
            bad.returncode != 0
            and any(
                "校验和不一致" in str(item.get("message", ""))
                for item in bad_diags
            )
            and not bad_cache.exists()
            and not bad_target.exists(),
            "归档校验和不一致快速失败且不写入缓存与安装目录",
            f"实际 {detail_of(bad)} 诊断={bad_diags} "
            f"缓存={bad_cache.exists()} 安装={bad_target.exists()}",
        )

        wrong_project = work / "回滚工程"
        write_file(
            wrong_project / "moon.mod",
            'name = "acme/wrong_app"\n\nversion = "0.1.0"\n\n'
            'import {\n  "acme/wrong@0.1.0",\n}\n\nsource = "src"\n',
        )
        write_file(wrong_project / "src" / "moon.pkg", "")
        write_file(wrong_project / "src" / "lib.mbt", "pub fn ok() -> Int { 1 }\n")
        wrong = run_cmd([sun, "fetch"], cwd=wrong_project, env=env, timeout=120)
        wrong_diags = parse_diagnostics(wrong)
        wrong_target = wrong_project / ".mooncakes" / "acme" / "wrong"
        staging_left = list(
            (wrong_project / ".mooncakes" / "acme").glob("*.staging-*")
        ) if (wrong_project / ".mooncakes" / "acme").is_dir() else []
        reporter.check(
            wrong.returncode != 0
            and any(
                "归档模块名" in str(item.get("message", ""))
                and "已回滚" in str(item.get("message", ""))
                for item in wrong_diags
            )
            and not wrong_target.exists()
            and not staging_left,
            "归档模块身份不符时回滚安装目录且无暂存残留",
            f"实际 {detail_of(wrong)} 诊断={wrong_diags} "
            f"目标={wrong_target.exists()} 暂存={staging_left}",
        )


def _test_registry_add_remove(
    reporter: Reporter, sun: Path, work: Path
) -> None:
    registry = _LocalRegistry(
        {"acme/new": {"0.1.0": _registry_release("acme/new", "0.1.0")}}
    )
    with registry:
        home = work / "增删注册表主目录"
        _write_registry_config(home, registry.base_url)
        project = work / "增删注册表工程"
        write_file(
            project / "sun.mod",
            '[模块]\n名称 = "acme/tool"\n版本 = "0.1.0"\n',
        )
        write_file(project / "src" / "sun.pkg", '[包]\n类型 = "可执行"\n')
        write_file(project / "src" / "main.sun", "#语言 中文\n输出“甲”。\n")
        env = _clean_env(home, moon_home=str(home))
        added = run_cmd(
            [sun, "add", "acme/new@0.1.0"], cwd=project, env=env, timeout=120
        )
        manifest = (project / "moon.mod").read_text(encoding="utf-8")
        installed = project / ".mooncakes" / "acme" / "new" / "moon.mod"
        reporter.check(
            added.returncode == 0
            and '"acme/new@0.1.0"' in manifest
            and installed.is_file()
            and (project / "sun.lock").is_file(),
            "sun add 在线写入 moon.mod、安装依赖并刷新锁",
            f"实际 {detail_of(added)} 清单={manifest!r} 安装={installed.is_file()}",
        )
        removed = run_cmd(
            [sun, "remove", "acme/new"], cwd=project, env=env, timeout=120
        )
        manifest_after = (project / "moon.mod").read_text(encoding="utf-8")
        reporter.check(
            removed.returncode == 0
            and "acme/new" not in manifest_after
            and not installed.exists(),
            "sun remove 清理 moon.mod 声明与 .mooncakes 安装目录",
            f"实际 {detail_of(removed)} 清单={manifest_after!r} 安装={installed.exists()}",
        )


def _test_long_cache_path(reporter: Reporter, sun: Path, work: Path) -> None:
    registry = _LocalRegistry(
        {"acme/demo": {"0.1.0": _registry_release("acme/demo", "0.1.0")}}
    )
    deep = work / "longpath-root" / ("x" * 140) / ("y" * 120)
    try:
        with registry:
            deep.mkdir(parents=True, exist_ok=True)
            _write_registry_config(deep, registry.base_url)
            project = work / "长路径工程"
            write_file(
                project / "moon.mod",
                'name = "acme/long"\n\nversion = "0.1.0"\n\n'
                'import {\n  "acme/demo@0.1.0",\n}\n\nsource = "src"\n',
            )
            write_file(project / "src" / "moon.pkg", "")
            write_file(project / "src" / "lib.mbt", "pub fn ok() -> Int { 1 }\n")
            env = _clean_env(deep, moon_home=str(deep))
            fetched = run_cmd([sun, "fetch"], cwd=project, env=env, timeout=120)
            api_hash = hashlib.sha256(registry.base_url.encode("utf-8")).hexdigest()
            module_hash = hashlib.sha256(b"acme/demo").hexdigest()
            version_hash = hashlib.sha256(b"0.1.0").hexdigest()
            metadata_path = (
                deep
                / "cache"
                / "registry"
                / "metadata"
                / "v1"
                / api_hash
                / module_hash
                / "releases"
                / (version_hash + ".json")
            )
            archive_path = (
                deep / "registry" / "cache" / "acme" / "demo" / "0.1.0.zip"
            )
            installed = project / ".mooncakes" / "acme" / "demo" / "moon.mod"
            reporter.check(
                fetched.returncode == 0
                and len(str(metadata_path)) > 260
                and len(str(archive_path)) > 260
                and _long_exists(metadata_path)
                and _long_exists(archive_path)
                and installed.is_file(),
                "超过 260 字符的 MOON_HOME 缓存与元数据路径可正常读写",
                f"实际 {detail_of(fetched)} 元数据路径长度={len(str(metadata_path))} "
                f"存在={_long_exists(metadata_path)} 归档存在={_long_exists(archive_path)} "
                f"安装={installed.is_file()}",
            )
    finally:
        _remove_long_tree(deep)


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
        partial(_test_default_moon_core, sun=sun, work=work),
        partial(_test_fake_moon_not_invoked, sun=sun, work=work),
        partial(_test_local_http_registry_flow, sun=sun, work=work),
        partial(_test_offline_frozen_reject_network, sun=sun, work=work),
        partial(_test_checksum_and_install_rollback, sun=sun, work=work),
        partial(_test_registry_add_remove, sun=sun, work=work),
        partial(_test_long_cache_path, sun=sun, work=work),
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
