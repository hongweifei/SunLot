"""工程清单的创建、依赖增删与清单错误路径。"""

from __future__ import annotations

import shutil
from pathlib import Path

from 辅助 import (
    Reporter,
    detail_of,
    module_manifest,
    package_manifest,
    run_cmd,
    write_file,
    write_library_project,
)

from .夹具 import base_check, is_subsequence_lines


def _test_new(reporter: Reporter, sun: Path, work: Path) -> None:
    exe_project = work / "新建可执行"
    if exe_project.exists():
        shutil.rmtree(exe_project)
    created = run_cmd([sun, "new", str(exe_project)], cwd=work)
    mod_text = (
        (exe_project / "sun.mod").read_text(encoding="utf-8")
        if (exe_project / "sun.mod").is_file()
        else ""
    )
    pkg_text = (
        (exe_project / "src" / "sun.pkg").read_text(encoding="utf-8")
        if (exe_project / "src" / "sun.pkg").is_file()
        else ""
    )
    gitignore = (
        (exe_project / ".gitignore").read_text(encoding="utf-8")
        if (exe_project / ".gitignore").is_file()
        else ""
    )
    reporter.check(
        created.returncode == 0
        and "[模块]" in mod_text
        and "名称 =" in mod_text
        and "[包]" in pkg_text
        and '类型 = "可执行"' in pkg_text
        and (exe_project / "src" / "main.sun").is_file()
        and "_build/" in gitignore
        and "sun.lock" not in gitignore,
        "sun new 可执行模板使用区块 DSL",
        f"实际 {detail_of(created)} mod={mod_text[:200]!r} pkg={pkg_text[:200]!r} "
        f"gitignore={gitignore!r}",
    )

    lib_project = work / "新建库"
    if lib_project.exists():
        shutil.rmtree(lib_project)
    created_lib = run_cmd([sun, "new", "--库", str(lib_project)], cwd=work)
    lib_pkg = (
        (lib_project / "src" / "sun.pkg").read_text(encoding="utf-8")
        if (lib_project / "src" / "sun.pkg").is_file()
        else ""
    )
    reporter.check(
        created_lib.returncode == 0
        and (lib_project / "sun.mod").is_file()
        and "[模块]"
        in (lib_project / "sun.mod").read_text(encoding="utf-8")
        and "[包]" in lib_pkg
        and '类型 = "库"' in lib_pkg
        and (lib_project / "src" / "lib.sun").is_file()
        and not (lib_project / "src" / "main.sun").exists(),
        "sun new --库 生成库模板",
        f"实际 {detail_of(created_lib)} pkg={lib_pkg[:200]!r}",
    )



def _test_add_remove(reporter: Reporter, sun: Path, work: Path) -> None:
    dependency = write_library_project(work / "增删依赖库", "增删依赖库")
    project = work / "增删工程"
    if project.exists():
        shutil.rmtree(project)
    original = (
        "# 顶部注释必须保留\n"
        "[模块]\n"
        '名称 = "增删工程"\n'
        '版本 = "0.1.0"\n'
        '许可证 = "Apache-2.0"\n'
        '描述 = "注释与顺序测试"\n'
        "\n"
        "# 原有依赖注释\n"
        "[依赖.已有依赖]\n"
        '路径 = "../增删依赖库"\n'
    )
    write_file(project / "sun.mod", original)
    write_file(project / "src" / "sun.pkg", package_manifest("可执行"))
    write_file(project / "src" / "main.sun", "#语言 中文\n输出“增删工程”。\n")

    added = run_cmd(
        [sun, "add", "新增依赖", "../增删依赖库"], cwd=project, timeout=120
    )
    after_add = (
        (project / "sun.mod").read_text(encoding="utf-8")
        if (project / "sun.mod").is_file()
        else ""
    )
    reporter.check(
        added.returncode == 0
        and "[依赖.新增依赖]" in after_add
        and "增删依赖库" in after_add
        and "# 顶部注释必须保留" in after_add
        and "# 原有依赖注释" in after_add
        and is_subsequence_lines(original, after_add),
        "sun add 写入依赖并保留注释与顺序",
        f"实际 {detail_of(added)} 内容={after_add[:500]!r}",
    )

    removed = run_cmd([sun, "remove", "新增依赖"], cwd=project, timeout=120)
    after_remove = (
        (project / "sun.mod").read_text(encoding="utf-8")
        if (project / "sun.mod").is_file()
        else ""
    )
    reporter.check(
        removed.returncode == 0
        and "[依赖.新增依赖]" not in after_remove
        and "新增依赖" not in after_remove
        and "# 顶部注释必须保留" in after_remove
        and "# 原有依赖注释" in after_remove
        and "[依赖.已有依赖]" in after_remove
        and is_subsequence_lines(original, after_remove),
        "sun remove 删除依赖并保留注释与顺序",
        f"实际 {detail_of(removed)} 内容={after_remove[:500]!r}",
    )
