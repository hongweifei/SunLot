#!/usr/bin/env python3
"""WSL 单次调用驱动：在 Linux 内批量执行冷构建与运行并返回结构化测量。"""

from __future__ import annotations

import base64
import json
import os
import shutil
import signal
import sys
import time
from pathlib import Path

OUTPUT_LIMIT = 65536


def encode_file(path: Path) -> str:
    if not path.is_file():
        return ""
    data = path.read_bytes()
    if len(data) > OUTPUT_LIMIT:
        data = data[-OUTPUT_LIMIT:]
    return base64.b64encode(data).decode("ascii")


def run_child(argv: list[str], cwd: Path, env: dict[str, str], timeout: float, tag: str) -> dict:
    out_path = cwd / f"_wsl_{tag}_out.txt"
    err_path = cwd / f"_wsl_{tag}_err.txt"
    out_path.unlink(missing_ok=True)
    err_path.unlink(missing_ok=True)
    out_fd = os.open(str(out_path), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
    err_fd = os.open(str(err_path), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
    child_env = dict(os.environ)
    child_env.update(env)
    if argv and argv[0] == "moon":
        moon_bin = os.path.expanduser("~/.moon/bin/moon")
        if os.path.isfile(moon_bin):
            argv = [moon_bin, *argv[1:]]
            child_env["PATH"] = os.path.expanduser("~/.moon/bin") + ":" + child_env.get("PATH", "")
    started = time.perf_counter()
    pid = os.fork()
    if pid == 0:
        try:
            os.chdir(str(cwd))
            os.dup2(out_fd, 1)
            os.dup2(err_fd, 2)
            os.execvpe(argv[0], argv, child_env)
        except Exception:
            os._exit(127)
    os.close(out_fd)
    os.close(err_fd)
    status = 0
    usage = None
    timed_out = False
    while True:
        waited, status, usage = os.wait4(pid, os.WNOHANG)
        if waited == pid:
            break
        if time.perf_counter() - started > timeout:
            timed_out = True
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
            _, status, usage = os.wait4(pid, 0)
            break
        time.sleep(0.002)
    elapsed_ms = (time.perf_counter() - started) * 1000.0
    cpu_ms = (usage.ru_utime + usage.ru_stime) * 1000.0 if usage else 0.0
    maxrss = int(usage.ru_maxrss) * 1024 if usage else 0
    if os.WIFEXITED(status):
        returncode = os.WEXITSTATUS(status)
    elif os.WIFSIGNALED(status):
        returncode = 128 + os.WTERMSIG(status)
    else:
        returncode = -1
    result = {
        "returncode": returncode,
        "timed_out": timed_out,
        "wall_ms": elapsed_ms,
        "cpu_ms": cpu_ms,
        "maxrss_bytes": maxrss,
        "stdout": encode_file(out_path),
        "stderr": encode_file(err_path),
    }
    out_path.unlink(missing_ok=True)
    err_path.unlink(missing_ok=True)
    return result


def find_artifact(project: Path, candidates: list[str]) -> str | None:
    for rel in candidates:
        path = project / rel
        if path.is_file():
            try:
                head = path.read_bytes()[:4]
            except OSError:
                continue
            if head == b"\x7fELF":
                if not os.access(path, os.X_OK):
                    os.chmod(path, 0o755)
                return rel
    for path in sorted((project / "_build").rglob("*")):
        if not path.is_file() or path.suffix in (".o", ".obj", ".a", ".so", ".dll"):
            continue
        if path.name not in ("main", "main.exe", "src", "src.exe"):
            continue
        try:
            if path.read_bytes()[:4] == b"\x7fELF":
                os.chmod(path, 0o755)
                return path.relative_to(project).as_posix()
        except OSError:
            continue
    return None


def main() -> int:
    config_path = Path(sys.argv[1])
    config = json.loads(config_path.read_text(encoding="utf-8"))
    project = Path(config["project"])
    timeout = float(config.get("timeout", 300))
    result: dict = {"builds": [], "runs": [], "error": ""}
    artifact_rel = config.get("artifact_rel", "")
    if config["mode"] == "moon":
        build_argv = list(config["build_argv"])
        build_env = dict(config.get("build_env", {}))
        builds = []
        for index in range(int(config.get("builds", 1))):
            shutil.rmtree(project / "_build", ignore_errors=True)
            outcome = run_child(
                build_argv, project, build_env, timeout, f"build{index}"
            )
            builds.append(outcome)
            if outcome["returncode"] != 0 or outcome["timed_out"]:
                break
        result["builds"] = builds
        if builds and (
            builds[-1]["returncode"] != 0 or builds[-1]["timed_out"]
        ):
            result["error"] = "构建失败"
        else:
            found = find_artifact(project, list(config.get("artifact_candidates", [])))
            if found is None:
                result["error"] = "未找到 ELF 可执行产物"
            else:
                artifact_rel = found
    result["artifact_rel"] = artifact_rel
    if not result["error"]:
        if not artifact_rel:
            result["error"] = "缺少运行产物"
        else:
            artifact = project / artifact_rel
            if not artifact.is_file():
                result["error"] = "运行产物不存在"
            else:
                os.chmod(artifact, 0o755)
                runs = []
                total = int(config.get("warmups", 0)) + int(config.get("repeats", 1))
                for index in range(total):
                    outcome = run_child(
                        [str(artifact)], project, {}, timeout, f"run{index}"
                    )
                    runs.append(outcome)
                    if outcome["returncode"] != 0 or outcome["timed_out"]:
                        break
                result["runs"] = runs
    Path(config["output"]).write_text(
        json.dumps(result, ensure_ascii=False), encoding="utf-8"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
