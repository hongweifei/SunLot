from __future__ import annotations

import re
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
    diagnostic_codes,
    install_vendored_packages,
    make_project,
    moon_executable,
    moon_home,
    resolve_sun,
    run_cmd,
)

HERE = Path(__file__).resolve().parent
FIXTURES = HERE / "用例"


def _imports(manifest: Path) -> list[str]:
    text = manifest.read_text(encoding="utf-8")
    return re.findall(r'"([^"]+)"\s*=\s*"[^"]+"', text)


def _sun_project(work: Path, label: str, fixture: Path) -> Path:
    project = make_project(work / f"{label}_sun", fixture / "main.mbt")
    shutil.copyfile(fixture / "sun.pkg", project / "src" / "sun.pkg")
    vendored = fixture / "third_party"
    if vendored.is_dir():
        install_vendored_packages(project, vendored)
    return project


def _moon_project(work: Path, label: str, fixture: Path, imports: list[str]) -> Path:
    project = work / f"{label}_moon"
    if project.exists():
        shutil.rmtree(project)
    first = imports[0].split("/") if imports else ["moonbitlang", "itest", "main"]
    module_name = "/".join(first[:2]) if len(first) >= 3 else label
    project.mkdir(parents=True)
    (project / "moon.mod").write_text(f'name = "{module_name}"\nversion = "0.1.0"\n', encoding="utf-8")
    import_lines = "\n".join(f'  "{item}",' for item in imports)
    (project / "main").mkdir()
    (project / "main" / "moon.pkg").write_text(
        'options("is-main": true)\n\nimport {\n' + import_lines + "\n}\n", encoding="utf-8"
    )
    shutil.copyfile(fixture / "main.mbt", project / "main" / "main.mbt")
    third_party = fixture / "third_party"
    if third_party.is_dir():
        for child in (third_party / first[0] / first[1]).iterdir():
            if child.name == "moon.mod":
                continue
            target = project / child.name
            if target.exists():
                shutil.rmtree(target)
            shutil.copytree(child, target)
            mbti = target / "pkg.generated.mbti"
            if mbti.exists():
                mbti.unlink()
            (target / "moon.pkg").write_text("", encoding="utf-8")
    return project


def _compare(reporter: Reporter, sun: Path, work: Path, label: str, fixture: str) -> None:
    source = FIXTURES / fixture
    imports = _imports(source / "sun.pkg")
    sun_project = _sun_project(work, label, source)
    compiled, artifacts = build_project(sun, sun_project, "windows-x86_64")
    if compiled.returncode != 0 or not artifacts:
        reporter.fail(f"{label} 构建", f"期望生成产物；实际 {detail_of(compiled)}")
        return
    reporter.ok(f"{label} 构建")
    ran = run_cmd([artifacts[0]], timeout=60)
    actual = decode(ran.stdout).replace("\r\n", "\n")
    moon_project = _moon_project(work, label, source, imports)
    completed = run_cmd([moon_executable(), "run", "main", "--target", "native"], cwd=moon_project, timeout=300, env={"MOON_HOME": str(moon_home())})
    if completed.returncode != 0:
        reporter.fail(f"{label} moonc 对照", f"moonc 运行失败：{detail_of(completed)}")
        return
    expected = decode(completed.stdout).replace("\r\n", "\n")
    reporter.check(actual == expected and ran.returncode == completed.returncode, f"{label} moonc 对照", f"moonc 输出={expected!r}；sun 输出={actual!r}")


def _visibility(reporter: Reporter, sun: Path, work: Path) -> None:
    fixture = FIXTURES / "只读错误"
    project = _sun_project(work, "只读错误", fixture)
    compiled, _ = build_project(sun, project, "windows-x86_64")
    codes = set(diagnostic_codes(compiled))
    reporter.check(compiled.returncode != 0 and "SE2008" in codes, "只读错误跨包构造拒绝", f"期望失败且诊断含 SE2008；实际退出码={compiled.returncode} 诊断={sorted(codes)}")


def run(reporter: Reporter, sun: Path, work: Path) -> None:
    tasks = [
        partial(_compare, sun=sun, work=work, label="命名错误", fixture="命名错误"),
        partial(_compare, sun=sun, work=work, label="可错函数值", fixture="可错函数值"),
        partial(_visibility, sun=sun, work=work),
    ]
    并发执行(reporter, tasks)


def main() -> int:
    sun = resolve_sun()
    reporter = Reporter("生态值边界")
    with WorkDir("ecosystem_values") as work:
        run(reporter, sun, work)
    return reporter.finish()


if __name__ == "__main__":
    raise SystemExit(main())
