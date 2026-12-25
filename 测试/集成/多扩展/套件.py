"""多扩展端到端套件：`.moon` 工程级 MoonBit 语法扩展。"""

from __future__ import annotations

import shutil
from functools import partial
from pathlib import Path

from 辅助 import (
    Reporter,
    并发执行,
    WorkDir,
    build_project,
    decode,
    detail_of,
    install_vendored_packages,
    parse_diagnostics,
    resolve_sun,
    run_cmd,
)

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "用例"
TARGET = "windows-x86_64"
TARGET_ARGS = ["--backend", "原生", "--target", TARGET, "--profile", "debug"]


def _copy_project(work: Path, label: str) -> Path:
    project = work / label
    if project.exists():
        shutil.rmtree(project)
    shutil.copytree(FIXTURES / label, project)
    vendored = project / "third_party"
    if vendored.is_dir():
        install_vendored_packages(project, vendored)
        shutil.rmtree(vendored)
    return project


def _run_built(reporter: Reporter, label: str, completed, artifacts, expected: str) -> None:
    if completed.returncode != 0 or not artifacts:
        reporter.fail(
            f"{label} 构建",
            f"期望生成产物；实际 {detail_of(completed)} 产物数={len(artifacts)}",
        )
        return
    reporter.ok(f"{label} 构建")
    ran = run_cmd([artifacts[0]], timeout=60)
    out = decode(ran.stdout)
    reporter.check(
        ran.returncode == 0 and out == expected and decode(ran.stderr) == "",
        f"{label} 运行",
        (
            f"期望输出={expected!r} 退出码=0 标准错误=''；"
            f"实际输出={out!r} 退出码={ran.returncode} "
            f"标准错误={decode(ran.stderr)!r}"
        ),
    )


def test_moon_executable(reporter: Reporter, sun: Path, work: Path) -> None:
    """`.moon` 独立工程构建运行，显式文件也可被检查、构建与运行。"""
    project = _copy_project(work, "月亮可执行")
    completed, artifacts = build_project(sun, project, TARGET)
    _run_built(reporter, "月亮可执行", completed, artifacts, "moon-ok\n")

    explicit_dir = work / "显式月亮"
    explicit_dir.mkdir(parents=True, exist_ok=True)
    explicit_file = explicit_dir / "独立.moon"
    explicit_file.write_text(
        'fn main {\n  println("explicit-moon")\n}\n', encoding="utf-8"
    )
    checked = run_cmd(
        [sun, "check", *TARGET_ARGS, explicit_file], cwd=explicit_dir, timeout=120
    )
    reporter.check(
        checked.returncode == 0 and not parse_diagnostics(checked),
        "显式 .moon 文件 check",
        f"期望退出码 0 且无诊断；实际 {detail_of(checked)}",
    )
    ran = run_cmd(
        [sun, "run", *TARGET_ARGS, explicit_file], cwd=explicit_dir, timeout=120
    )
    reporter.check(
        ran.returncode == 0 and decode(ran.stdout) == "explicit-moon\n",
        "显式 .moon 文件 run",
        (
            f"期望输出='explicit-moon\\n' 退出码=0；实际输出={decode(ran.stdout)!r} "
            f"退出码={ran.returncode} 详情={detail_of(ran)}"
        ),
    )
    built = run_cmd(
        [sun, "build", *TARGET_ARGS, explicit_file], cwd=explicit_dir, timeout=120
    )
    explicit_artifacts = [
        path for path in explicit_dir.rglob("*.exe") if path.is_file()
    ]
    reporter.check(
        built.returncode == 0 and len(explicit_artifacts) > 0,
        "显式 .moon 文件 build",
        f"期望退出码 0 且生成产物；实际 {detail_of(built)} 产物={explicit_artifacts}",
    )


def test_mixed_sun_moon_calls(reporter: Reporter, sun: Path, work: Path) -> None:
    """同一包内 `.sun` 与 `.moon` 双向调用，并且 `sun test` 发现 `.moon` 测试。"""
    project = _copy_project(work, "双语法互调")
    completed, artifacts = build_project(sun, project, TARGET)
    _run_built(reporter, "双语法互调", completed, artifacts, "20\n")
    tested = run_cmd(
        [sun, "test", *TARGET_ARGS, "moon_case"], cwd=project, timeout=120
    )
    out = decode(tested.stdout)
    manifest = project / "_build" / TARGET / "debug" / "test_manifest.json"
    manifest_text = manifest.read_text(encoding="utf-8") if manifest.is_file() else ""
    reporter.check(
        tested.returncode == 0
        and "通过：moon_case" in out
        and "测试.moon" in manifest_text
        and '"passed": 1' in manifest_text,
        "sun test 发现 .moon 测试",
        (
            f"期望退出码 0、输出含“通过：moon_case”且清单记录 测试.moon；"
            f"实际退出码={tested.returncode} 输出={out[:300]!r} "
            f"清单={manifest_text[:300]!r} 详情={detail_of(tested)}"
        ),
    )


def test_mbt_consumer_links_moon_package(reporter: Reporter, sun: Path, work: Path) -> None:
    """`.mbt` 消费者导入并链接以 `.moon` 提供的本地源码生态包。"""
    project = _copy_project(work, "生态链接")
    completed, artifacts = build_project(sun, project, TARGET)
    _run_built(reporter, "mbt 消费 .moon 生态包", completed, artifacts, "41\n")


def test_format_moon(reporter: Reporter, sun: Path, work: Path) -> None:
    """`sun fmt` 接受显式 `.moon` 文件并按 MoonBit 语法格式化。"""
    fmt_dir = work / "格式月亮"
    fmt_dir.mkdir(parents=True, exist_ok=True)
    fmt_file = fmt_dir / "格式.moon"
    fmt_file.write_bytes("fn f() {\r\n  // 注释\r\n}\r\n".encode("utf-8"))
    formatted = run_cmd([sun, "fmt", fmt_file], cwd=fmt_dir, timeout=60)
    after = run_cmd([sun, "fmt", "--check", fmt_file], cwd=fmt_dir, timeout=60)
    expected = "fn f() {\n  // 注释\n}\n"
    actual = fmt_file.read_text(encoding="utf-8")
    reporter.check(
        formatted.returncode == 0
        and after.returncode == 0
        and actual == expected,
        "sun fmt 格式化 .moon",
        (
            f"期望格式化后零退出码且内容={expected!r}；"
            f"实际格式化={formatted.returncode} 终检={after.returncode} "
            f"内容={actual!r} 详情={detail_of(formatted)}"
        ),
    )


def test_unsupported_extension(reporter: Reporter, sun: Path, work: Path) -> None:
    """不支持的扩展名仍被拒绝，诊断列出 `.sun`、`.mbt` 与 `.moon`。"""
    project = _copy_project(work, "不支持扩展名")
    bad_file = project / "说明.txt"
    checked = run_cmd(
        [sun, "check", *TARGET_ARGS, bad_file], cwd=project, timeout=60
    )
    diagnostics = parse_diagnostics(checked)
    messages = " ".join(str(item.get("message", "")) for item in diagnostics)
    reporter.check(
        checked.returncode != 0
        and ".sun" in messages
        and ".mbt" in messages
        and ".moon" in messages,
        "不支持扩展名 check 诊断",
        (
            f"期望非零退出码且诊断列出 .sun、.mbt 与 .moon；"
            f"实际 {detail_of(checked)} 诊断={diagnostics[:1]}"
        ),
    )
    fmt = run_cmd([sun, "fmt", bad_file], cwd=project, timeout=60)
    fmt_diagnostics = parse_diagnostics(fmt)
    fmt_messages = " ".join(
        str(item.get("message", "")) for item in fmt_diagnostics
    )
    reporter.check(
        fmt.returncode != 0
        and ".sun" in fmt_messages
        and ".mbt" in fmt_messages
        and ".moon" in fmt_messages,
        "不支持扩展名 fmt 诊断",
        f"期望非零退出码且诊断列出三种扩展名；实际 {detail_of(fmt)} 诊断={fmt_diagnostics[:1]}",
    )


def _run(reporter: Reporter, sun: Path, work: Path) -> None:
    for name in (
        "月亮可执行",
        "双语法互调",
        "生态链接",
        "格式月亮",
        "不支持扩展名",
    ):
        target = work / name
        if target.exists():
            shutil.rmtree(target)
    tasks = [
        partial(test_moon_executable, sun=sun, work=work),
        partial(test_mixed_sun_moon_calls, sun=sun, work=work),
        partial(test_mbt_consumer_links_moon_package, sun=sun, work=work),
        partial(test_format_moon, sun=sun, work=work),
        partial(test_unsupported_extension, sun=sun, work=work),
    ]
    并发执行(reporter, tasks)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("多扩展")
    with WorkDir("多扩展") as work:
        _run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
