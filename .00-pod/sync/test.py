import os
import subprocess
import tempfile

import sync

root = tempfile.mkdtemp()
env = {
    "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t",
}
os.environ.update(env)


def run(path, *args):
    return subprocess.run(["git", "-C", path, *args], capture_output=True, text=True, check=True).stdout.strip()


def bare(name):
    path = os.path.join(root, name)
    subprocess.run(["git", "init", "-q", "--bare", "-b", "main", path], check=True)
    return path


repos = {name: bare(name) for name in ("gitlab", "hub1", "hub2")}
work = os.path.join(root, "work")
subprocess.run(["git", "init", "-q", "-b", "main", work], check=True)


def commit(message):
    run(work, "commit", "-q", "--allow-empty", "-m", message)
    return run(work, "rev-parse", "HEAD")


def push(name, spec, *flags):
    run(work, "push", "-q", *flags, repos[name], spec)


def head(name, ref="refs/heads/main"):
    out = run(repos[name], "for-each-ref", "--format=%(objectname)", ref)
    return out or None


state = {}


def cycle(names=("gitlab", "hub1", "hub2")):
    global state
    state = sync.sync(os.path.join(root, "cache"), "p", {n: (repos[n], {}) for n in names}, state)


def check(label, expected, ref="refs/heads/main", names=("gitlab", "hub1", "hub2")):
    got = {n: head(n, ref) for n in names}
    assert all(v == expected for v in got.values()), (label, got, expected)
    print("ok", label)


first = commit("one")
push("hub1", "HEAD:main")
cycle(("gitlab", "hub1"))
check("initial copy into empty repos", first, names=("gitlab", "hub1"))
cycle()
check("new empty upstream", first)
second = commit("two")
push("gitlab", "HEAD:main")
cycle()
check("commit from gitlab", second)
third = commit("three")
push("hub2", "HEAD:main")
cycle()
check("commit from an upstream", third)
run(work, "reset", "-q", "--hard", first)
rewritten = commit("rewritten")
push("hub1", "HEAD:main", "-f")
cycle()
check("force push", rewritten)
push("gitlab", "HEAD:topic")
cycle()
check("branch creation", rewritten, "refs/heads/topic")
push("hub2", ":topic")
cycle()
check("branch deletion", None, "refs/heads/topic")
left = commit("left")
push("gitlab", "HEAD:main")
run(work, "reset", "-q", "--hard", rewritten)
right = commit("right")
push("hub1", "HEAD:main")
cycle()
assert head("gitlab") == left and head("hub1") == right and head("hub2") == rewritten
print("ok conflict left untouched")
push("gitlab", f"{right}:main", "-f")
cycle()
check("conflict resolved by hand", right)
repos["gitlab"] = bare("gitlab-after-reset")
cycle()
check("emptied side is refilled, nothing deleted", right)
