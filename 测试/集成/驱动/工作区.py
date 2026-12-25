"""工作区、成员选择与配置档继承。"""

from __future__ import annotations

import json
import shutil
from pathlib import Path

from 辅助 import (
    Reporter,
    decode,
    detail_of,
    expected_artifact_path,
    module_manifest,
    package_manifest,
    parse_diagnostics,
    run_cmd,
    write_file,
    write_library_project,
)

from .样例 import base_check


def _make_profile_workspace(work: Path) -> Path:
    workspace = work / "配置工作区"
    if workspace.exists():
        shutil.rmtree(workspace)
    write_file(
        workspace / "sun.work",
        "# 工作区配置\n"
        "[工作区]\n"
        '成员 = ["应用成员", "库成员"]\n'
        "\n"
        "[配置.debug]\n"
        "优化 = 0\n"
        "调试信息 = 真\n"
        '后端 = "原生"\n'
        '目标 = "windows-x86_64"\n'
        "\n"
        "[配置.release]\n"
        "优化 = 2\n"
        "调试信息 = 假\n"
        '后端 = "原生"\n'
        '目标 = "linux-x86_64"\n'
        "\n"
        "[配置.交叉]\n"
        '继承 = "release"\n'
        '目标 = "windows-x86_64"\n',
    )
    app = workspace / "应用成员"
    write_file(
        app / "sun.mod",
        module_manifest(
            "应用成员",
            description="工作区应用",
            extra=(
                "[配置.交叉]\n"
                "优化 = 1\n"
                "调试信息 = 真\n"
            ),
        ),
    )
    write_file(app / "src" / "sun.pkg", package_manifest("可执行"))
    write_file(app / "src" / "main.sun", "#语言 中文\n输出“工作区应用”。\n")
    write_file(
        app / "src" / "工作区测试.sun",
        "#语言 中文\n测试“工作区基本功能”如下：断言真。\n",
    )
    write_library_project(workspace / "库成员", "库成员")
    return workspace


def _test_workspace_and_profiles(
    reporter: Reporter, sun: Path, work: Path
) -> None:
    workspace = _make_profile_workspace(work)

    # 工作区 --all 检查、构建与测试；-p 与 --package 选择成员。
    checked_all = base_check(sun, workspace, "--all")
    checked_one = base_check(sun, workspace, "-p", "库成员")
    diags_all = parse_diagnostics(checked_all)
    reporter.check(
        checked_all.returncode == 0
        and not any(d.get("severity") == "error" for d in diags_all)
        and checked_one.returncode == 0
        and not any(
            d.get("severity") == "error" for d in parse_diagnostics(checked_one)
        ),
        "工作区 check --all 与 -p",
        f"all={detail_of(checked_all)} one={detail_of(checked_one)}",
    )

    built_all = run_cmd(
        [
            sun,
            "build",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
            "--all",
        ],
        cwd=workspace,
        timeout=240,
    )
    app_artifact = expected_artifact_path(
        workspace, "windows-x86_64", "debug", "应用成员"
    )
    reporter.check(
        built_all.returncode == 0 and app_artifact.is_file(),
        "工作区 build --all 按路径约定产出",
        f"实际 {detail_of(built_all)} 期望产物={app_artifact} 存在={app_artifact.exists()}",
    )
    if app_artifact.is_file():
        ran = run_cmd([app_artifact], timeout=60)
        reporter.check(
            ran.returncode == 0
            and decode(ran.stdout) == "工作区应用\n"
            and decode(ran.stderr) == "",
            "工作区应用产物运行",
            f"实际输出={decode(ran.stdout)!r} 退出码={ran.returncode}",
        )

    built_pkg = run_cmd(
        [
            sun,
            "build",
            "--backend",
            "原生",
            "--profile",
            "交叉",
            "--package",
            "应用成员",
        ],
        cwd=workspace,
        timeout=240,
    )
    profile_artifact = expected_artifact_path(
        workspace, "windows-x86_64", "交叉", "应用成员"
    )
    reporter.check(
        built_pkg.returncode == 0 and profile_artifact.is_file(),
        "工作区 --package 与 --profile 继承构建",
        (
            f"实际 {detail_of(built_pkg)} 期望产物={profile_artifact} "
            f"存在={profile_artifact.exists()}"
        ),
    )

    ran_workspace = run_cmd(
        [
            sun,
            "run",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
            "--package",
            "应用成员",
        ],
        cwd=workspace,
        timeout=180,
    )
    reporter.check(
        ran_workspace.returncode == 0
        and decode(ran_workspace.stdout) == "工作区应用\n"
        and decode(ran_workspace.stderr) == "",
        "工作区 run --package 应用成员",
        (
            f"实际输出={decode(ran_workspace.stdout)!r} 退出码={ran_workspace.returncode} "
            f"标准错误={decode(ran_workspace.stderr)!r}"
        ),
    )

    tested_all = run_cmd(
        [
            sun,
            "test",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
            "--all",
        ],
        cwd=workspace,
        timeout=240,
    )
    tested_diags = parse_diagnostics(tested_all)
    reporter.check(
        tested_all.returncode == 0
        and not any(d.get("severity") == "error" for d in tested_diags),
        "工作区 test --all",
        f"实际 {detail_of(tested_all)}",
    )

    # 缺少成员的工作区返回 SJ2xxx 且退出码 3。
    bad_ws = work / "缺失成员工作区"
    if bad_ws.exists():
        shutil.rmtree(bad_ws)
    write_file(
        bad_ws / "sun.work",
        "[工作区]\n成员 = [\"不存在成员\"]\n",
    )
    bad_ws_result = base_check(sun, bad_ws, "--all")
    bad_ws_diags = parse_diagnostics(bad_ws_result)
    reporter.check(
        bad_ws_result.returncode == 3
        and any(str(d.get("code", "")).startswith("SJ2") for d in bad_ws_diags),
        "工作区缺失成员报 SJ2 退出码 3",
        f"实际 {detail_of(bad_ws_result)}",
    )
