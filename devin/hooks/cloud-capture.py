"""Run a parent-directory Cloud hook in one explicitly selected clone.

CLI 0.14.1 can record events in a clone but cannot find it from ~/repos.
Never infer a destination from the prompt or from a tool's path.
"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

LIMIT = 16 * 1024 * 1024


def outside(folder, candidate):
    target = Path(candidate).resolve()
    return target != folder and folder not in target.parents


def capture():
    parent = Path.cwd()
    name = os.environ.get("ENTIRE_DEVIN_CLOUD_REPO", "")
    if not name or name in (".", "..") or "/" in name or "\\" in name:
        return
    # Match the entry exactly, even on a case-insensitive volume.
    if name not in os.listdir(parent):
        return
    repo = parent / name
    if repo.is_symlink() or not repo.is_dir():
        return
    local = repo / ".entire/settings.local.json"
    for item in (repo / ".git", repo / ".entire", local):
        if item.is_symlink() or not item.exists():
            return
    if not local.is_file() or json.loads(local.read_bytes()).get("external_agents") is not True:
        return

    # Never run a tool from the target clone or its siblings.
    env = os.environ.copy()
    env["PATH"] = os.pathsep.join(
        d for d in env.get("PATH", "").split(os.pathsep)
        if os.path.isabs(d) and outside(parent, d)
    )
    entire = shutil.which("entire", path=env["PATH"])
    if not entire or not outside(parent, entire):
        return
    for key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE"):
        env.pop(key, None)
    raw = sys.stdin.buffer.read(LIMIT + 1)
    if len(raw) > LIMIT:
        return
    if not re.fullmatch(r"devin-[0-9a-f]{32}", json.loads(raw).get("session_id", "")):
        return
    # The CLI enforces its own tracking, trust and enablement checks.
    subprocess.run([entire, "hooks", "devin", sys.argv[1]], input=raw,
                   cwd=repo, env=env, timeout=25, check=False)


if __name__ == "__main__":
    try:
        capture()
    except (OSError, ValueError, TypeError, AttributeError, RecursionError, subprocess.TimeoutExpired):
        pass
