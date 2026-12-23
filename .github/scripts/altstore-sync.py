#!/usr/bin/env python3
"""Maintain only altstore-source from official stable releases."""
import hashlib, json, os, re, subprocess, sys, tempfile
from pathlib import Path

REPO = "cl1107/airhand"
UPSTREAM = "sqlpxc/airhand"
BRANCH = "refs/heads/altstore-source"
VERIFIER = "5d7dd59cd8e9ef4fdec5010aaf8331deb6ffed622dd65b616f67b51a3b5e3db7"
def run(*args):
    return subprocess.check_output(args)
def require(ok, message):
    if not ok:
        raise RuntimeError(message)
def release(path):
    return json.loads(run("gh", "api", f"repos/{UPSTREAM}/releases/{path}"))
def version(v):
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", v), "not a stable version")
    return tuple(map(int, v.split(".")))
def asset(rel, v):
    name = f"Airhand_{v}_ios-unsigned.ipa"
    url = f"https://github.com/{UPSTREAM}/releases/download/v{v}/{name}"
    require(rel["tag_name"] == "v"+v and not rel["draft"] and not rel["prerelease"], "unexpected release")
    candidates = [x for x in rel["assets"] if x["name"] == name and x["browser_download_url"] == url]
    require(len(candidates) == 1, "missing official IPA")
    a = candidates[0]
    require(re.fullmatch(r"sha256:[0-9a-f]{64}", a.get("digest") or "") and 0 < a["size"] <= 104857600, "unsafe asset metadata")
    return a
def main():
    require(os.environ["GITHUB_REPOSITORY"] == REPO and os.environ["GITHUB_REF"] == "refs/heads/main" and os.environ["GITHUB_ACTOR_ID"] == "21985353", "unexpected workflow context")
    run("git", "fetch", "--no-tags", "origin", BRANCH)
    old = run("git", "rev-parse", "FETCH_HEAD").decode().strip()
    old_bytes = run("git", "show", f"{old}:source.json")
    previous = json.loads(old_bytes)
    current = previous["apps"][0]["versions"][0]
    historical = asset(release("tags/v"+current["version"]), current["version"])
    require(historical["digest"] == "sha256:"+current["sha256"] and historical["size"] == current["size"] and historical["browser_download_url"] == current["downloadURL"], "published asset changed; review needed")
    latest = release("latest")
    require(re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", latest["tag_name"]), "unexpected release tag")
    v = latest["tag_name"][1:]
    a = asset(latest, v)
    require(version(v) >= version(current["version"]), "refusing rollback")
    if v == current["version"]:
        print(f"Already current: {v}")
        return
    verifier = run("git", "show", f"{old}:verify-release.py")
    require(hashlib.sha256(verifier).hexdigest() == VERIFIER, "verifier changed; review needed")
    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp)
        (d/"verify.py").write_bytes(verifier)
        (d/"release.json").write_text(json.dumps(latest))
        (d/"previous.json").write_bytes(old_bytes)
        subprocess.run(["curl","--fail","--silent","--show-error","--location","--proto","=https","--proto-redir","=https","--max-time","180","--max-filesize","104857600",a["browser_download_url"],"-o",str(d/"official.ipa")], check=True)
        result = run(sys.executable, str(d/"verify.py"), str(d/"release.json"), str(d/"official.ipa"), "--previous", str(d/"previous.json"))
    new = json.loads(result)
    entry = new["apps"][0]["versions"].pop(0)
    require(entry["version"] == v and entry["minOSVersion"] == "17.0" and new == previous, "source structure or OS changed")
    # Switch only after the verifier and structure checks have succeeded.
    run("git","-c","core.hooksPath=/dev/null","switch","--detach",old)
    Path("source.json").write_bytes(result)
    run("git","add","--","source.json")
    require(run("git","diff","--cached","--name-only").decode().strip() == "source.json", "unexpected changes")
    run("git","-c","core.hooksPath=/dev/null","-c","user.name=github-actions[bot]","-c","user.email=41898282+github-actions[bot]@users.noreply.github.com","commit","-m",f"Update AltStore to verified Airhand iOS {v}")
    head = run("git","rev-parse","HEAD").decode().strip()
    run("git","push",f"--force-with-lease={BRANCH}:{old}","origin",f"{head}:{BRANCH}")
    actual = run("git","ls-remote","origin",BRANCH).decode().split()[0]
    require(actual == head, "branch verification failed")
    print(f"Updated official iOS {v} at {head}")
if __name__ == "__main__":
    main()
