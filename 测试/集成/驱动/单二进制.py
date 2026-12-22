"""一体化 `sun` 单二进制端到端流程测试。

覆盖：`sun new` 新建工程 → `sun check` → `sun build` → 产物运行/`sun run`
→ `sun test` → `sun fmt` / `sun fmt --check` → `sun clean`。
工程同时包含 `.sun` 与 `.mbt` 双输入，覆盖 Windows x86_64 与 WSL Linux x86_64。
"""

from __future__ import annotations

import shutil
import sys
from pathlib import Path

from 辅助 import (  # noqa: E402
    Reporter,
    build_project,
    decode,
    expected_artifact_path,
    parse_diagnostics,
    run_cmd,
    run_wsl,
    wsl_available,
)


def _detail(completed) -> str:
    diags = parse_diagnostics(completed)
    text = decode(completed.stderr + completed.stdout).strip()
    return f"退出码={completed.returncode} 诊断={diags[:1]} 输出={text[:300]!r}"


def test_single_binary_flow(reporter: Reporter, sun: Path, work: Path) -> None:
    project = work / "新建工程"
    if project.exists():
        shutil.rmtree(project)
    created = run_cmd([sun, "new", str(project)], cwd=work)
    mod_text = (
        (project / "sun.mod").read_text(encoding="utf-8")
        if (project / "sun.mod").is_file()
        else ""
    )
    pkg_text = (
        (project / "src" / "sun.pkg").read_text(encoding="utf-8")
        if (project / "src" / "sun.pkg").is_file()
        else ""
    )
    if (
        created.returncode != 0
        or not mod_text.strip()
        or "[模块]" not in mod_text
        or "名称 =" not in mod_text
        or not pkg_text.strip()
        or "[包]" not in pkg_text
        or '类型 = "可执行"' not in pkg_text
    ):
        reporter.fail(
            "sun new 新建工程",
            '期望按区块 DSL 生成 sun.mod([模块]) 与 src/sun.pkg([包] 类型="可执行")；'
            f"实际 {_detail(created)} mod={mod_text[:200]!r} pkg={pkg_text[:200]!r}",
        )
        return
    reporter.ok("sun new 新建工程")
    # 写入受控双语法源与测试声明，格式文件保留未格式化空白用于 fmt 验证。
    (project / "src" / "main.sun").write_text(
        "#语言 中文\n"
        "测试“中文测试”如下：\n"
        "    断言真。\n"
        "输出“你好，世界！”。\n",
        encoding="utf-8",
    )
    (project / "src" / "辅助.mbt").write_text(
        "pub fn 辅助值() -> Int32 { return 1 }\n",
        encoding="utf-8",
    )

    for target in ("windows-x86_64", "linux-x86_64"):
        checked = run_cmd(
            [
                sun,
                "check",
                "--backend",
                "原生",
                "--target",
                target,
                "--profile",
                "debug",
                project,
            ]
        )
        if checked.returncode == 0 and not parse_diagnostics(checked):
            reporter.ok(f"一体化工程 {target} check")
        else:
            reporter.fail(
                f"一体化工程 {target} check",
                f"期望退出码 0 且无诊断；实际 {_detail(checked)}",
            )

    built_win, win_artifacts = build_project(sun, project, "windows-x86_64")
    if built_win.returncode != 0 or not win_artifacts:
        reporter.fail(
            "一体化工程 windows-x86_64 build",
            f"期望生成产物；实际 {_detail(built_win)} 产物数={len(win_artifacts)}",
        )
        return
    expected_win = expected_artifact_path(
        project, "windows-x86_64", "debug", "新建工程"
    )
    reporter.check(
        expected_win.is_file(),
        "一体化工程 windows-x86_64 build 默认产物路径",
        f"期望 {expected_win}；实际产物={[str(p) for p in win_artifacts]}",
    )
    reporter.ok("一体化工程 windows-x86_64 build")
    win_exe = expected_win if expected_win.is_file() else win_artifacts[0]
    ran_win = run_cmd([win_exe], timeout=60)
    reporter.check(
        ran_win.returncode == 0
        and decode(ran_win.stdout) == "你好，世界！\n"
        and decode(ran_win.stderr) == "",
        "一体化工程 windows-x86_64 产物运行",
        (
            "期望输出='你好，世界！\\n' 退出码=0；实际 "
            f"输出={decode(ran_win.stdout)!r} 退出码={ran_win.returncode} "
            f"标准错误={decode(ran_win.stderr)!r}"
        ),
    )

    ran_cmd = run_cmd(
        [
            sun,
            "run",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
        ],
        cwd=project,
        timeout=90,
    )
    reporter.check(
        ran_cmd.returncode == 0
        and decode(ran_cmd.stdout) == "你好，世界！\n"
        and decode(ran_cmd.stderr) == "",
        "一体化工程 sun run",
        (
            "期望输出='你好，世界！\\n' 退出码=0；实际 "
            f"输出={decode(ran_cmd.stdout)!r} 退出码={ran_cmd.returncode} "
            f"标准错误={decode(ran_cmd.stderr)!r}"
        ),
    )

    tested = run_cmd(
        [
            sun,
            "test",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
        ],
        cwd=project,
        timeout=90,
    )
    tested_diags = parse_diagnostics(tested)
    reporter.check(
        tested.returncode == 0
        and not any(d.get("severity") == "error" for d in tested_diags),
        "一体化工程 sun test",
        (
            f"期望退出码 0 且无错误诊断；实际退出码={tested.returncode} "
            f"诊断={tested_diags[:1]} 输出={decode(tested.stdout + tested.stderr)[:300]!r}"
        ),
    )

    # Linux x86_64：构建并在 WSL 运行。
    linux_sources = sorted(
        str(p.relative_to(project))
        for p in (project / "src").rglob("*")
        if p.is_file()
    ) if (project / "src").is_dir() else []
    built_linux, linux_artifacts = build_project(sun, project, "linux-x86_64")
    if built_linux.returncode != 0 or not linux_artifacts:
        reporter.fail(
            "一体化工程 linux-x86_64 build",
            f"期望生成产物；实际 {_detail(built_linux)} 产物数={len(linux_artifacts)} "
            f"源目录={project / 'src'} 源文件={linux_sources}",
        )
    else:
        expected_linux = expected_artifact_path(
            project, "linux-x86_64", "debug", "新建工程"
        )
        reporter.check(
            expected_linux.is_file(),
            "一体化工程 linux-x86_64 build 默认产物路径",
            f"期望 {expected_linux}；实际产物={[str(p) for p in linux_artifacts]}",
        )
        reporter.ok("一体化工程 linux-x86_64 build")
        if not wsl_available():
            reporter.fail("一体化工程 linux-x86_64 WSL 运行", "环境缺少 wsl.exe")
        else:
            ran_linux = run_wsl(linux_artifacts[0], timeout=60)
            reporter.check(
                ran_linux.returncode == 0
                and decode(ran_linux.stdout) == "你好，世界！\n"
                and decode(ran_linux.stderr) == "",
                "一体化工程 linux-x86_64 WSL 运行",
                (
                    "期望输出='你好，世界！\\n' 退出码=0；实际 "
                    f"输出={decode(ran_linux.stdout)!r} 退出码={ran_linux.returncode} "
                    f"标准错误={decode(ran_linux.stderr)!r}"
                ),
            )

    # 格式化：夹具位于工程源目录，重新生成后验证 --check 与格式化。
    fmt_file = project / "src" / "格式样例.sun"
    fmt_file.parent.mkdir(parents=True, exist_ok=True)
    fmt_file.write_text("如果甲大于零：\n输出“甲”。\n", encoding="utf-8")
    before_fmt = fmt_file.read_text(encoding="utf-8")
    pre_check = run_cmd([sun, "fmt", "--check", fmt_file], cwd=project)
    reporter.check(
        pre_check.returncode != 0,
        "sun fmt --check 拒绝未格式化文件",
        f"期望非零退出码；实际 {_detail(pre_check)}",
    )
    formatted = run_cmd([sun, "fmt", fmt_file], cwd=project)
    post_check = run_cmd([sun, "fmt", "--check", fmt_file], cwd=project)
    reporter.check(
        formatted.returncode == 0
        and post_check.returncode == 0
        and fmt_file.read_text(encoding="utf-8") != before_fmt,
        "sun fmt 格式化后 --check 通过",
        (
            f"fmt 退出码={formatted.returncode} 后置 check 退出码={post_check.returncode} "
            f"内容已变化={fmt_file.read_text(encoding='utf-8') != before_fmt}；"
            f"fmt 输出={decode(formatted.stderr + formatted.stdout)[:200]!r}"
        ),
    )

    # 清理：sun clean 移除构建产物。
    cleaned = run_cmd([sun, "clean"], cwd=project)
    remaining = [p for p in (win_exe, *linux_artifacts) if p.exists()]
    reporter.check(
        cleaned.returncode == 0
        and not remaining
        and not (project / "_build").exists(),
        "sun clean 清理构建产物与 _build",
        (
            f"期望退出码 0 且 _build 移除；实际退出码={cleaned.returncode} "
            f"残留={remaining} _build存在={(project / '_build').exists()}"
        ),
    )
