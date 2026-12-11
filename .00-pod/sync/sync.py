import base64
import hashlib
import hmac
import json
import os
import subprocess
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CONFIG = os.environ.get("SYNC_CONFIG", "/config")
DATA = os.environ.get("SYNC_DATA", "/data")
GITLAB = os.environ.get("SYNC_GITLAB_URL", "http://workhorse:8181")
APP_ID = os.environ.get("SYNC_APP_ID", "")
INTERVAL = int(os.environ.get("SYNC_INTERVAL", "60"))
HIDDEN = "gitlab"

tokens = {}
pending = set()
wake = threading.Condition()


def log(*parts):
    print(time.strftime("%H:%M:%S"), *parts, flush=True)


def read(name):
    with open(os.path.join(CONFIG, name)) as f:
        return f.read().strip()


def links():
    result = {}
    with open(os.path.join(CONFIG, "links")) as f:
        for line in f:
            fields = line.split()
            if len(fields) == 2:
                result.setdefault(fields[0], []).append(fields[1])
    return result


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def app_jwt():
    now = int(time.time())
    head = b64(json.dumps({"alg": "RS256", "typ": "JWT"}).encode())
    body = b64(json.dumps({"iat": now - 60, "exp": now + 540, "iss": APP_ID}).encode())
    message = head + b"." + body
    signature = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", os.path.join(CONFIG, "github-app.pem")],
        input=message, capture_output=True, check=True,
    ).stdout
    return (message + b"." + b64(signature)).decode()


def github_api(path, bearer, payload=None):
    request = urllib.request.Request(
        "https://api.github.com" + path,
        data=None if payload is None else json.dumps(payload).encode(),
        headers={"Authorization": "Bearer " + bearer, "Accept": "application/vnd.github+json", "User-Agent": "sync"},
        method="GET" if payload is None else "POST",
    )
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.load(response)


def github_token(repo):
    token, expiry = tokens.get(repo, ("", 0))
    if time.time() < expiry:
        return token
    bearer = app_jwt()
    installation = github_api(f"/repos/{repo}/installation", bearer)["id"]
    token = github_api(
        f"/app/installations/{installation}/access_tokens", bearer, {"repositories": [repo.split("/")[1]]}
    )["token"]
    tokens[repo] = (token, time.time() + 3000)
    return token


def auth(user, secret):
    header = "Authorization: Basic " + base64.b64encode(f"{user}:{secret}".encode()).decode()
    return {"GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "http.extraHeader", "GIT_CONFIG_VALUE_0": header}


def git(cache, env, *args, check=True):
    result = subprocess.run(
        ["git", "-C", cache, *args], capture_output=True, text=True, timeout=600,
        env={**os.environ, "GIT_TERMINAL_PROMPT": "0", **env},
    )
    if check and result.returncode:
        raise RuntimeError(f"git {args[0]}: {result.stderr.strip()[-300:]}")
    return result


def refs_of(cache, side):
    url, env = side
    output = git(cache, env, "ls-remote", "--heads", "--tags", url).stdout
    result = {}
    for line in output.splitlines():
        sha, ref = line.split("\t")
        if not ref.endswith("^{}"):
            result[ref] = sha
    return result


def newest(cache, shas):
    for candidate in shas:
        if all(git(cache, {}, "merge-base", "--is-ancestor", other, candidate, check=False).returncode == 0 for other in shas):
            return candidate
    return None


def sync(cache, name, sides, state):
    if not os.path.isdir(cache):
        subprocess.run(["git", "init", "-q", "--bare", cache], check=True)
    refs = {side: refs_of(cache, sides[side]) for side in sides}
    known = set(state.get("sides", []))
    base = dict(state.get("refs", {}))
    if any(not values for values in refs.values()):
        base, known = {}, set()
    names = set(base).union(*[set(values) for values in refs.values()])
    if all(refs[side].get(ref) == base.get(ref) for ref in names for side in sides) and known == set(sides):
        return state
    for index, side in enumerate(sides):
        url, env = sides[side]
        git(cache, env, "fetch", "-q", "--prune", "--no-tags", url,
            f"+refs/heads/*:refs/sides/{index}/heads/*", f"+refs/tags/*:refs/sides/{index}/tags/*")
    result = {}
    for ref in sorted(names, key=lambda r: (r not in ("refs/heads/main", "refs/heads/master"), r)):
        before = base.get(ref)
        values = {side: refs[side].get(ref) for side in sides}
        if before is None:
            changed = {v for v in values.values() if v}
        else:
            changed = {v for side, v in values.items() if v != before and not (v is None and side not in known)}
        if not changed:
            target = before
        elif len(changed) == 1:
            target = changed.pop()
        else:
            target = None if None in changed else newest(cache, list(changed))
            if target is None:
                log("CONFLICT", name, ref, " ".join(f"{s}={(v or 'deleted')[:8]}" for s, v in values.items()))
                if before:
                    result[ref] = before
                continue
        done = True
        for side, value in values.items():
            if value == target:
                continue
            url, env = sides[side]
            pushed = git(cache, env, "push", "--porcelain", f"--force-with-lease={ref}:{value or ''}", url,
                         f"{target or ''}:{ref}", check=False)
            if pushed.returncode:
                done = False
                log("REFUSED", name, ref, side, (pushed.stdout + pushed.stderr).strip()[-300:])
            else:
                log("synced", name, ref, "->", side, (target or "deleted")[:8])
        keep = target if done else before
        if keep:
            result[ref] = keep
    return {"sides": sorted(sides), "refs": result}


def run(project):
    upstreams = links().get(project)
    if not upstreams:
        return
    sides = {HIDDEN: (f"{GITLAB}/{project}.git", auth("root", read("gitlab.token")))}
    for repo in upstreams:
        sides[repo] = (f"https://github.com/{repo}.git", auth("x-access-token", github_token(repo)))
    key = project.replace("/", "__")
    state_file = os.path.join(DATA, key + ".json")
    state = {}
    if os.path.exists(state_file):
        with open(state_file) as f:
            state = json.load(f)
    state = sync(os.path.join(DATA, key + ".git"), project, sides, state)
    with open(state_file + ".tmp", "w") as f:
        json.dump(state, f)
    os.replace(state_file + ".tmp", state_file)


def schedule(projects):
    with wake:
        pending.update(projects)
        wake.notify()


def worker():
    last = 0
    while True:
        with wake:
            if not pending:
                wake.wait(max(1, last + INTERVAL - time.time()))
        try:
            if time.time() - last >= INTERVAL:
                last = time.time()
                schedule(links())
            while True:
                with wake:
                    if not pending:
                        break
                    project = pending.pop()
                try:
                    run(project)
                except Exception as error:
                    log("ERROR", project, str(error)[-400:])
        except Exception as error:
            log("ERROR", str(error)[-400:])


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code):
        self.send_response(code)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        if not 0 < length <= 26_000_000:
            return self.reply(400)
        body = self.rfile.read(length)
        secret = read("webhook.secret")
        try:
            if self.path == "/github":
                expected = "sha256=" + hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()
                if not hmac.compare_digest(expected.encode(), self.headers.get("X-Hub-Signature-256", "").encode()):
                    return self.reply(401)
                repo = json.loads(body).get("repository", {}).get("full_name", "").lower()
                found = [p for p, repos in links().items() if repo in (r.lower() for r in repos)]
            elif self.path == "/gitlab":
                if not hmac.compare_digest(secret.encode(), self.headers.get("X-Gitlab-Token", "").encode()):
                    return self.reply(401)
                path = json.loads(body).get("project", {}).get("path_with_namespace", "").lower()
                found = [p for p in links() if p.lower() == path]
            else:
                return self.reply(404)
        except (ValueError, AttributeError):
            return self.reply(400)
        log("event", self.path[1:], " ".join(found) or "no link")
        schedule(found)
        self.reply(202)


def main():
    threading.Thread(target=worker, daemon=True).start()
    ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()


if __name__ == "__main__":
    main()
