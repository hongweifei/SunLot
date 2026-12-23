"""工程管理诊断、错误格式与退出码。"""

from __future__ import annotations

import shutil
from pathlib import Path

from 辅助 import (
    Reporter,
    decode,
    detail_of,
    module_manifest,
    package_manifest,
    parse_diagnostics,
    run_cmd,
    write_executable_project,
    write_file,
)

from .夹具 import base_check


def _test_diagnostics_and_formats(
    reporter: Reporter, sun: Path, work: Path
) -> None:
    bad_manifest = work / "坏清单工程"
    if bad_manifest.exists():
        shutil.rmtree(bad_manifest)
    write_file(
        bad_manifest / "sun.mod",
        "[模块]\n名称 = \"坏清单工程\"\n未知字段 = \"非法\"\n",
    )
    write_file(bad_manifest / "src" / "sun.pkg", package_manifest("可执行"))
    write_file(bad_manifest / "src" / "main.sun", "#语言 中文\n输出“坏”。\n")

    sj1_json = run_cmd(
        [
            sun,
            "check",
            "--error-format",
            "json",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
        ],
        cwd=bad_manifest,
        timeout=120,
    )
    sj1_diags = parse_diagnostics(sj1_json)
    sj1_text = run_cmd(
        [
            sun,
            "check",
            "--error-format",
            "text",
            "--backend",
            "原生",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
        ],
        cwd=bad_manifest,
        timeout=120,
    )
    sj1_text_out = decode(sj1_text.stderr + sj1_text.stdout)
    reporter.check(
        sj1_json.returncode == 3
        and any(str(d.get("code", "")).startswith("SJ1") for d in sj1_diags)
        and all(
            key in sj1_diags[0]
            for key in ("severity", "code", "file", "line", "column", "message")
        )
        and sj1_text.returncode == 3
        and "SJ1" in sj1_text_out
        and not sj1_text_out.lstrip().startswith(("{", "[")),
        "SJ1 清单错误、退出码 3 与 json/text 格式",
        (
            f"json={detail_of(sj1_json)} text={detail_of(sj1_text)} "
            f"text_out={sj1_text_out[:300]!r}"
        ),
    )

    # SJ2 依赖路径缺失。
    missing_dep = write_executable_project(work / "缺依赖工程", "缺依赖工程")
    write_file(
        missing_dep / "sun.mod",
        module_manifest(
            "缺依赖工程",
            extra='[依赖.缺失库]\n路径 = "../不存在的依赖目录"\n',
        ),
    )
    sj2 = base_check(sun, missing_dep)
    sj2_diags = parse_diagnostics(sj2)
    reporter.check(
        sj2.returncode == 3
        and any(str(d.get("code", "")).startswith("SJ2") for d in sj2_diags),
        "缺失依赖目录报 SJ2 退出码 3",
        f"实际 {detail_of(sj2)}",
    )

    # SJ3 未知配置档与继承环。
    valid = write_executable_project(work / "配置检查工程", "配置检查工程")
    sj3_profile = base_check(sun, valid, profile="不存在配置档")
    sj3_diags = parse_diagnostics(sj3_profile)
    cyclic = write_executable_project(
        work / "配置环工程",
        "配置环工程",
        extra_mod=(
            "[配置.甲]\n继承 = \"乙\"\n"
            "\n"
            "[配置.乙]\n继承 = \"甲\"\n"
        ),
    )
    sj3_cycle = base_check(sun, cyclic, profile="甲")
    sj3_cycle_diags = parse_diagnostics(sj3_cycle)
    reporter.check(
        sj3_profile.returncode == 3
        and any(str(d.get("code", "")).startswith("SJ3") for d in sj3_diags)
        and sj3_cycle.returncode == 3
        and any(str(d.get("code", "")).startswith("SJ3") for d in sj3_cycle_diags),
        "未知配置档与配置继承环报 SJ3 退出码 3",
        f"profile={detail_of(sj3_profile)} cycle={detail_of(sj3_cycle)}",
    )

    invalid_target = run_cmd(
        [
            sun,
            "check",
            "--backend",
            "原生",
            "--target",
            "不存在的目标",
            "--profile",
            "debug",
        ],
        cwd=valid,
        timeout=120,
    )
    wasm_target = run_cmd(
        [
            sun,
            "check",
            "--backend",
            "原生",
            "--target",
            "wasm32",
            "--profile",
            "debug",
        ],
        cwd=valid,
        timeout=120,
    )
    invalid_backend = run_cmd(
        [
            sun,
            "check",
            "--backend",
            "不存在后端",
            "--target",
            "windows-x86_64",
            "--profile",
            "debug",
        ],
        cwd=valid,
        timeout=120,
    )
    reporter.check(
        invalid_target.returncode == 3
        and any(
            str(d.get("code", "")).startswith("SJ3")
            for d in parse_diagnostics(invalid_target)
        )
        and wasm_target.returncode == 3
        and any(
            str(d.get("code", "")).startswith("SJ3")
            for d in parse_diagnostics(wasm_target)
        )
        and invalid_backend.returncode == 3
        and any(
            str(d.get("code", "")).startswith("SJ3")
            for d in parse_diagnostics(invalid_backend)
        ),
        "非法目标、wasm32 与非法后端报 SJ3 退出码 3",
        (
            f"target={detail_of(invalid_target)} wasm={detail_of(wasm_target)} "
            f"backend={detail_of(invalid_backend)}"
        ),
    )
