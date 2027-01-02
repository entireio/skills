"""Run a Cloud hook that starts in ~/repos in the clone that it is for.

CLI 0.14.1 can record events in a clone but cannot find it from ~/repos. That is
the clone that ENTIRE_DEVIN_CLOUD_REPO names or, if that is not set, the only one
where recording is on. Otherwise the CLI decides.
Never infer a destination from the prompt or from a tool's path.
"""
import json
import os
from pathlib import Path
import re
import shutil
import signal
import sys
import tempfile

LIMIT = 16 * 1024 * 1024


def outside(folder, candidate):
    target = Path(candidate).resolve()
    return target != folder and folder not in target.parents


def opted_in(repo):
    if repo.is_symlink() or not repo.is_dir():
        return False
    local = repo / ".entire/settings.local.json"
    for item in (repo / ".git", repo / ".entire", local):
        if item.is_symlink() or not item.exists():
            return False
    try:
        return local.is_file() and json.loads(local.read_bytes()).get("external_agents") is True
    except (OSError, ValueError, AttributeError):
        return False


def capture():
    parent = Path.cwd()
    raw = sys.stdin.buffer.read(LIMIT + 1)
    if len(raw) > LIMIT:
        return
    cloud = re.fullmatch(r"devin-[0-9a-f]{32}", json.loads(raw).get("session_id", ""))
    name = os.environ.get("ENTIRE_DEVIN_CLOUD_REPO")
    # Names come from the directory, so they match exactly on every volume.
    clones = [parent / n for n in os.listdir(parent) if name in (None, n)] if cloud else []
    clones = [c for c in clones if opted_in(c)]
    if name is not None and not clones:
        return
    folder = clones[0] if len(clones) == 1 else parent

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
    with tempfile.TemporaryFile() as event:
        event.write(raw)
        event.seek(0)
        os.dup2(event.fileno(), 0)
    os.chdir(folder)
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    # Become the CLI. As its parent, this script would be recorded as the session's
    # owner, and the CLI ends a session whose owner has exited.
    # The CLI enforces its own tracking, trust and enablement checks.
    os.execve(entire, [entire, "hooks", "devin", sys.argv[1]], env)


if __name__ == "__main__":
    try:
        capture()
    except (OSError, ValueError, TypeError, AttributeError, RecursionError):
        pass
