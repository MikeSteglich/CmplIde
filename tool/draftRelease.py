#!/usr/bin/env python3
"""Puts the packages of one or more runs of "Desktop builds" into the draft of a release on GitHub. A draft is visible only to
people who may write to the repository; it is published by hand on its page.

    tool/draftRelease.py studio --run 123456789 --tag v1.0.0 --notes notes.md
    tool/draftRelease.py cmpl   --run 123456789 --tag v3.0.0 --notes notes.md --commit <commit of Cmpl2>
    tool/draftRelease.py pycmpl --run 123456789 --tag v4.0.0 --notes notes.md --commit <commit of pyCmpl>

If the systems were built in several runs, give all of them: --run 123 456 789. A run has the packages of the systems
whose build and tests were successful, so a run in which one system failed can be given, too; each package may be there
only once.

--check only checks whether the runs have all files. Needs the program gh, signed in with write access to the
repository."""

import argparse
import fnmatch
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

OWNER = "MikeSteglich"
PRODUCTS = {"studio": ("CmplIde", "Cmpl Studio"), "cmpl": ("Cmpl2", "CMPL"), "pycmpl": ("pyCmpl", "pyCMPL")}
# one file for each system; a wheel names the oldest system it runs on, @ is the version
FILES = {
    "studio": ["CmplStudio-macos-arm64.dmg", "CmplStudio-macos-x86_64.dmg", "CmplStudio-windows-x86_64.zip",
               "CmplStudio-linux-x86_64.zip"],
    "cmpl": ["Cmpl-macos-arm64.zip", "Cmpl-macos-x86_64.zip", "Cmpl-windows-x86_64.zip", "Cmpl-linux-x86_64.zip"],
    "pycmpl": ["pycmpl-@-py3-none-macosx_*_arm64.whl", "pycmpl-@-py3-none-macosx_*_x86_64.whl",
               "pycmpl-@-py3-none-win_amd64.whl", "pycmpl-@-py3-none-manylinux_*_x86_64.whl"],
}


def api(*args, out=None):
    """answer of the GitHub API, or its content written into the file out"""
    res = subprocess.run(["gh", "api", *args], stdout=out or subprocess.PIPE, stderr=subprocess.PIPE)
    if res.returncode != 0:
        sys.exit(f"gh api {' '.join(args)}\n{res.stderr.decode()}")
    return None if out else json.loads(res.stdout or "null")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("product", choices=PRODUCTS)
    ap.add_argument("--run", required=True, nargs="+", help="numbers of the runs in CmplIde, from their addresses")
    ap.add_argument("--tag", required=True, help="v and the version, e.g. v1.0.0")
    ap.add_argument("--commit", help="commit the tag belongs to (default for studio: the one of the run, if there is only one)")
    ap.add_argument("--notes", type=Path, help="file with the text of the release (Markdown)")
    ap.add_argument("--check", action="store_true", help="only check the files, create nothing")
    args = ap.parse_args()
    repo, title = PRODUCTS[args.product]
    if not re.fullmatch(r"v\d+\.\d+\.\d+", args.tag):
        ap.error("--tag needs v and three numbers, e.g. v1.0.0")

    wanted = [f.replace("@", args.tag[1:]) for f in FILES[args.product]]

    # each package is an artifact of its own with the name of the file, attached only if build and tests were successful
    found, commits, others = {}, set(), set()  # found: wanted file -> run and artifact
    for number in dict.fromkeys(args.run):
        run = f"repos/{OWNER}/CmplIde/actions/runs/{number}"
        info = api(run)
        if info["status"] != "completed":
            sys.exit(f"Run {number} is not finished: {info['status']}")
        commits.add(info["head_sha"])
        for a in api(f"{run}/artifacts?per_page=100")["artifacts"]:
            name = a["name"]
            file = next((w for w in wanted if fnmatch.fnmatchcase(name, w)), None)
            if not file:
                if name.endswith((".whl", ".dmg", ".zip")):
                    others.add(name)
            elif a["expired"]:
                sys.exit(f"{number}: GitHub has already deleted {name}")
            elif file in found:
                sys.exit(f"{file} is there twice: runs {found[file][0]} and {number}")
            else:
                found[file] = (number, a)
    if missing := [w for w in wanted if w not in found]:
        sys.exit(f"The runs have no {', '.join(missing)}\nOther packages of the runs: {', '.join(sorted(others)) or 'none'}")
    commit = args.commit
    if not commit and args.product == "studio" and len(commits) == 1:
        commit = commits.pop()
    if not (commit or args.check):
        ap.error("--commit is necessary (always for cmpl and pycmpl, for studio with runs of different commits)")
    if not (args.notes or args.check):
        ap.error("--notes is necessary")

    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        files, sums = {}, ""
        for number, a in found.values():
            name = a["name"]
            print(f"{number}: {name} ({a['size_in_bytes'] / 1e6:.0f} MB)", flush=True)
            files[name] = tmp / name
            with open(files[name], "wb") as f:
                api(f"repos/{OWNER}/CmplIde/actions/artifacts/{a['id']}/zip", out=f)  # the file itself, not packed
            digest = hashlib.sha256(files[name].read_bytes()).hexdigest()
            if a["digest"] != f"sha256:{digest}":
                sys.exit(f"{name}: the download is not the file of the run")
            sums += f"{digest}  {name}\n"
        print(sums, end="")
        if args.check:
            print("All files are there, nothing was created (--check)")
            return

        for r in api(f"repos/{OWNER}/{repo}/releases?per_page=100"):
            if r["tag_name"] == args.tag:
                sys.exit(f"There is already a release or a draft {args.tag}: {r['html_url']}")
        files["SHA256SUMS.txt"] = tmp / "SHA256SUMS.txt"
        files["SHA256SUMS.txt"].write_text(sums)
        # GitHub accepts only the whole number of a commit
        commit = api(f"repos/{OWNER}/{repo}/commits/{commit}")["sha"]
        body = tmp / "release.json"
        body.write_text(json.dumps({
            "tag_name": args.tag, "target_commitish": commit, "name": f"{title} {args.tag[1:]}",
            "body": args.notes.read_text(encoding="utf-8"), "draft": True, "prerelease": False}))
        release = api("-X", "POST", f"repos/{OWNER}/{repo}/releases", "--input", str(body))
        for name in sorted(files):
            print("upload", name, flush=True)
            api("-X", "POST", "-H", "Content-Type: application/octet-stream", "--input", str(files[name]),
                f"https://uploads.github.com/repos/{OWNER}/{repo}/releases/{release['id']}/assets?name={name}")
        print(f"Draft, not public yet: {release['html_url']}")


if __name__ == "__main__":
    main()
