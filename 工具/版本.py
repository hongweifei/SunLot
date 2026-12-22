#!/usr/bin/env python3
"""SunLot 版本工具：单一版本来源、构建标识与一致性校验。

版本权威来源是仓库根目录的 `VERSION` 文件；下列位置由本工具同步：

- `moon.mod` 的 `version` 字段；
- `src/公共/版本.mbt` 的 `COMPILER_VERSION` 与 `COMPILER_BUILD_ID`；
- `测试/moon.mod` 的 `version` 字段与 `sunlot` 依赖版本。

构建标识格式为 `sunlot/<版本>+<开发|发布>.<源码摘要>`。源码摘要覆盖已提交源码树中
`src/公共/版本.mbt` 之外的文件，取 SHA-256 前 12 位；同一提交的标识可复算，开发
构建与发布构建仅在构建通道字段上不同。开发构建的标识由 `pre-commit` 钩子按暂存内容
写入；发布构建的标识由发布工作流在构建前以 `--发布` 重新生成。
"""

from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
VERSION_FILE = ROOT / "VERSION"
MOON_MOD = ROOT / "moon.mod"
TEST_MOON_MOD = ROOT / "测试" / "moon.mod"
VERSION_SOURCE = ROOT / "src" / "公共" / "版本.mbt"
VERSION_SOURCE_REL = "src/公共/版本.mbt"
GENERATED_INTERFACE = ROOT / "src" / "公共" / "pkg.generated.mbti"
CHANNEL_DEV = "开发"
CHANNEL_RELEASE = "发布"

SEMVER_RE = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$")
MANIFEST_VERSION_RE = re.compile(r'(?m)^(version\s*=\s*")([^"]*)(")')
DEPENDENCY_RE = re.compile(r'("sunlot@)([^"]*)(")')
SOURCE_VERSION_RE = re.compile(
    r'(?m)^(pub const COMPILER_VERSION\s*:\s*String\s*=\s*")([^"]*)(")'
)
SOURCE_BUILD_ID_RE = re.compile(
    r'(?m)^(pub fn compiler_build_id\(\) -> String \{\n\s*")([^"]*)("\n\})'
)
INTERFACE_VERSION_RE = re.compile(
    r'(?m)^(pub const COMPILER_VERSION\s*:\s*String\s*=\s*")([^"]*)(")'
)
BUILD_ID_RE = re.compile(r"^sunlot/(?P<version>[^+\s]+)\+(?P<channel>开发|发布)\.(?P<digest>[0-9a-f]{12})$")


class VersionError(RuntimeError):
    """版本工具执行失败时报告的错误。"""


def _read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def _write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as stream:
        stream.write(text)


def _git(*args: str) -> bytes:
    completed = subprocess.run(["git", *args], cwd=str(ROOT), capture_output=True)
    if completed.returncode != 0:
        message = completed.stderr.decode("utf-8", "replace").strip()
        raise VersionError(message or "git 命令失败：" + " ".join(args))
    return completed.stdout


def read_version() -> str:
    if not VERSION_FILE.is_file():
        raise VersionError("缺少版本文件 VERSION。")
    version = _read(VERSION_FILE).strip()
    if not SEMVER_RE.fullmatch(version):
        raise VersionError(f"VERSION 不是语义版本（主.次.修订）：{version!r}")
    return version


def _source_field(pattern: re.Pattern[str], label: str) -> str:
    match = pattern.search(_read(VERSION_SOURCE))
    if match is None:
        raise VersionError(f"src/公共/版本.mbt 缺少 {label} 声明。")
    return match.group(2)


def read_source_version() -> str:
    return _source_field(SOURCE_VERSION_RE, "COMPILER_VERSION")


def read_build_id() -> str:
    return _source_field(SOURCE_BUILD_ID_RE, "compiler_build_id")


def _entries(source: str) -> list[tuple[bytes, bytes, bytes]]:
    """读取索引或 HEAD 的（模式，对象标识，路径）三元组。"""
    entries: list[tuple[bytes, bytes, bytes]] = []
    if source == "index":
        raw = _git("ls-files", "-s", "-z")
        for record in raw.split(b"\0"):
            if not record:
                continue
            meta, path = record.split(b"\t", 1)
            mode, object_id, stage = meta.split(b" ")
            if stage != b"0":
                continue
            entries.append((mode, object_id, path))
        return entries
    if source == "head":
        raw = _git("ls-tree", "-r", "-z", "HEAD")
        for record in raw.split(b"\0"):
            if not record:
                continue
            meta, path = record.split(b"\t", 1)
            mode, kind, object_id = meta.split(b" ")
            if kind not in (b"blob", b"commit"):
                continue
            entries.append((mode, object_id, path))
        return entries
    raise VersionError(f"未知源码来源：{source}")


def source_digest(source: str) -> str:
    """按源码树计算 12 位摘要，摘要覆盖构建标识所在文件之外的源码文件。"""
    payload = sorted(
        path + b"\0" + mode + b" " + object_id + b"\n"
        for mode, object_id, path in _entries(source)
        if path.decode("utf-8", "surrogateescape") != VERSION_SOURCE_REL
    )
    if not payload:
        raise VersionError("源码树为空，无法计算源码摘要。")
    return hashlib.sha256(b"".join(payload)).hexdigest()[:12]


def head_digest() -> str | None:
    try:
        _git("rev-parse", "--verify", "HEAD")
    except VersionError:
        return None
    return source_digest("head")


def _replace(contents: str, pattern: re.Pattern[str], value: str, label: str) -> str:
    updated, count = pattern.subn(lambda match: match.group(1) + value + match.group(3), contents, count=1)
    if count == 0:
        raise VersionError(f"{label} 缺少版本声明。")
    return updated


def stamp(release: bool) -> str:
    """按当前索引重写构建标识并返回该标识。"""
    version = read_version()
    if read_source_version() != version:
        raise VersionError("COMPILER_VERSION 与 VERSION 不一致，请先同步版本。")
    channel = CHANNEL_RELEASE if release else CHANNEL_DEV
    build = f"sunlot/{version}+{channel}.{source_digest('index')}"
    contents = _read(VERSION_SOURCE)
    contents = _replace(contents, SOURCE_VERSION_RE, version, "COMPILER_VERSION")
    contents = _replace(contents, SOURCE_BUILD_ID_RE, build, "compiler_build_id")
    _write(VERSION_SOURCE, contents)
    return build


def build_id(release: bool) -> str:
    channel = CHANNEL_RELEASE if release else CHANNEL_DEV
    return f"sunlot/{read_version()}+{channel}.{source_digest('index')}"


def set_version(version: str) -> None:
    if not SEMVER_RE.fullmatch(version):
        raise VersionError(f"不是语义版本（主.次.修订）：{version!r}")
    _write(VERSION_FILE, version + "\n")
    _write(MOON_MOD, _replace(_read(MOON_MOD), MANIFEST_VERSION_RE, version, "moon.mod"))
    test_manifest = _replace(_read(TEST_MOON_MOD), MANIFEST_VERSION_RE, version, "测试/moon.mod")
    test_manifest = _replace(test_manifest, DEPENDENCY_RE, version, "测试/moon.mod 依赖")
    _write(TEST_MOON_MOD, test_manifest)
    _write(VERSION_SOURCE, _replace(_read(VERSION_SOURCE), SOURCE_VERSION_RE, version, "COMPILER_VERSION"))
    if GENERATED_INTERFACE.is_file():
        interface = _read(GENERATED_INTERFACE)
        if INTERFACE_VERSION_RE.search(interface):
            _write(GENERATED_INTERFACE, _replace(interface, INTERFACE_VERSION_RE, version, "生成接口"))
    stamp(release=False)


def bump(part: str) -> None:
    major, minor, patch = (int(item) for item in read_version().split("."))
    if part == "major":
        major, minor, patch = major + 1, 0, 0
    elif part == "minor":
        minor, patch = minor + 1, 0
    else:
        patch = patch + 1
    set_version(f"{major}.{minor}.{patch}")


def check(pending: bool = False, skip_digest: bool = False) -> list[str]:
    problems: list[str] = []
    try:
        version = read_version()
    except VersionError as error:
        return [str(error)]
    try:
        source_version = read_source_version()
    except VersionError as error:
        source_version = ""
        problems.append(str(error))
    if source_version and source_version != version:
        problems.append(f"COMPILER_VERSION（{source_version}）与 VERSION（{version}）不一致。")
    for path, label in ((MOON_MOD, "moon.mod"), (TEST_MOON_MOD, "测试/moon.mod")):
        match = MANIFEST_VERSION_RE.search(_read(path))
        if match is None:
            problems.append(f"{label} 缺少 version 字段。")
        elif match.group(2) != version:
            problems.append(f"{label} 的 version（{match.group(2)}）与 VERSION（{version}）不一致。")
    dependency = DEPENDENCY_RE.search(_read(TEST_MOON_MOD))
    if dependency is None:
        problems.append("测试/moon.mod 缺少 sunlot 依赖声明。")
    elif dependency.group(2) != version:
        problems.append(
            f"测试/moon.mod 的 sunlot 依赖（{dependency.group(2)}）与 VERSION（{version}）不一致。"
        )
    if GENERATED_INTERFACE.is_file():
        interface = INTERFACE_VERSION_RE.search(_read(GENERATED_INTERFACE))
        if interface is not None and interface.group(2) != version:
            problems.append(
                "src/公共/pkg.generated.mbti 的 COMPILER_VERSION"
                f"（{interface.group(2)}）与 VERSION（{version}）不一致；请运行 moon check 重新生成。"
            )
    try:
        current = read_build_id()
    except VersionError as error:
        current = ""
        problems.append(str(error))
    if current:
        match = BUILD_ID_RE.fullmatch(current)
        if match is None:
            problems.append(
                "构建标识格式错误（期望 sunlot/<版本>+<开发|发布>.<12 位摘要>）：" + current
            )
        else:
            if match.group("version") != version:
                problems.append(
                    f"构建标识版本（{match.group('version')}）与 VERSION（{version}）不一致。"
                )
            if not skip_digest:
                expected = source_digest("index") if pending else head_digest()
                if expected is None:
                    print("提示：仓库尚无提交，跳过源码摘要校验。")
                elif match.group("digest") != expected:
                    label = "暂存内容" if pending else "HEAD"
                    problems.append(
                        f"构建标识的源码摘要与{label}不一致："
                        f"标识为 {match.group('digest')}，{label}为 {expected}；"
                        "请执行 python 工具/版本.py 生成构建标识 并提交。"
                    )
    return problems


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="SunLot 版本工具")
    subparsers = parser.add_subparsers(dest="command", required=True)

    check_parser = subparsers.add_parser("校验", aliases=["check"], help="校验版本一致性与构建标识")
    check_parser.add_argument(
        "--待提交", "--pending", action="store_true", help="校验暂存内容的源码摘要（提交前使用）"
    )
    check_parser.add_argument(
        "--不校验摘要",
        "--skip-digest",
        action="store_true",
        help="只校验版本字段、语义版本格式与构建标识格式（pull_request 合并树使用）",
    )

    stamp_parser = subparsers.add_parser("生成构建标识", aliases=["stamp"], help="按暂存内容重写构建标识")
    stamp_parser.add_argument("--发布", "--release", action="store_true", help="标记为发布构建")

    id_parser = subparsers.add_parser("构建标识", aliases=["build-id"], help="打印构建标识而不写入")
    id_parser.add_argument("--发布", "--release", action="store_true", help="打印发布构建标识")

    set_parser = subparsers.add_parser("设置", aliases=["set"], help="设置发布版本并同步各版本位置")
    set_parser.add_argument("version", metavar="X.Y.Z")

    bump_parser = subparsers.add_parser("提升", aliases=["bump"], help="提升发布版本的指定段")
    bump_parser.add_argument("part", choices=["major", "minor", "patch"])

    subparsers.add_parser("标签", aliases=["tag"], help="打印发布标签名")

    args = parser.parse_args(argv)
    command = args.command
    release = getattr(args, "发布", False)
    try:
        if command in ("校验", "check"):
            problems = check(
                pending=getattr(args, "待提交", False),
                skip_digest=getattr(args, "不校验摘要", False),
            )
            for problem in problems:
                print("错误：" + problem, file=sys.stderr)
            if problems:
                return 1
            print(f"版本检查通过：{read_version()}，构建标识 {read_build_id()}。")
            return 0
        if command in ("生成构建标识", "stamp"):
            print(stamp(release=release))
            return 0
        if command in ("构建标识", "build-id"):
            print(build_id(release=release))
            return 0
        if command in ("设置", "set"):
            set_version(args.version)
            print(f"版本已设置为 {read_version()}，构建标识为 {read_build_id()}。")
            return 0
        if command in ("提升", "bump"):
            bump(args.part)
            print(f"版本已提升到 {read_version()}，构建标识为 {read_build_id()}。")
            return 0
        if command in ("标签", "tag"):
            print("v" + read_version())
            return 0
    except VersionError as error:
        print("错误：" + str(error), file=sys.stderr)
        return 2
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
