#!/usr/bin/env python3
"""Puts the packages of one or more runs of "Desktop builds" into the draft of a release on GitHub. A draft is visible only to
people who may write to the repository; it is published by hand on its page.

    tool/draftRelease.py studio --run 123456789 --tag v1.0.0 --notes notes.md
    tool/draftRelease.py cmpl   --run 123456789 --tag v3.0.0 --notes notes.md --commit <commit of Cmpl2>
    tool/draftRelease.py pycmpl --run 123456789 --tag v4.0.0 --notes notes.md --commit <commit of pyCmpl>

If the systems were built in several runs, give all of them: --run 123 456 789. Only systems whose build and tests were
successful are used, so a run in which one system failed can be given, too; a system may be successful only once.

--check only checks whether the runs have all files. The files of each product are the links in website/download.html, so
the page and the releases cannot differ. Needs the program gh, signed in with write access to the repository."""

import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

OWNER = "MikeSteglich"
PRODUCTS = {"studio": ("CmplIde", "Cmpl Studio"), "cmpl": ("Cmpl2", "CMPL"), "pycmpl": ("pyCmpl", "pyCMPL")}
PAGE = Path(__file__).resolve().parent.parent / "website" / "download.html"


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

    # latest/download/<file> or, for the wheels, download/<tag>/<file>
    links = re.findall(rf'href="https://github\.com/{OWNER}/{repo}/releases/(latest/download|download/[^/"]+)/([^"]+)"',
                       PAGE.read_text(encoding="utf-8"))
    wanted = {name for _, name in links}
    for where, name in links:
        if where not in ("latest/download", f"download/{args.tag}"):
            sys.exit(f"{PAGE.name} has another version than {args.tag}: {name}")
    if not wanted:
        sys.exit(f"{PAGE.name} has no files of {title}")

    # an artifact has the name of its job: the system
    artifacts, commits = {}, set()
    for number in dict.fromkeys(args.run):
        run = f"repos/{OWNER}/CmplIde/actions/runs/{number}"
        info = api(run)
        if info["status"] != "completed":
            sys.exit(f"Run {number} is not finished: {info['status']}")
        commits.add(info["head_sha"])
        good = {j["name"] for j in api(f"{run}/jobs?per_page=100")["jobs"] if j["conclusion"] == "success"}
        for a in api(f"{run}/artifacts?per_page=100")["artifacts"]:
            if a["name"] not in good:
                print(f"{number}: {a['name']} not used, its build or tests failed")
            elif a["expired"]:
                sys.exit(f"{number}: GitHub has already deleted {a['name']}")
            elif a["name"] in artifacts:
                sys.exit(f"{a['name']} is in more than one run: {artifacts[a['name']][0]} and {number}")
            else:
                artifacts[a["name"]] = (number, a)
    commit = args.commit
    if not commit and args.product == "studio" and len(commits) == 1:
        commit = commits.pop()
    if not (commit or args.check):
        ap.error("--commit is necessary (always for cmpl and pycmpl, for studio with runs of different commits)")
    if not (args.notes or args.check):
        ap.error("--notes is necessary")

    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        files, others = {}, set()
        for number, a in artifacts.values():
            print(f"{number}: {a['name']} ({a['size_in_bytes'] / 1e6:.0f} MB)", flush=True)
            archive = tmp / f"{a['id']}.zip"
            with open(archive, "wb") as f:
                api(f"repos/{OWNER}/CmplIde/actions/artifacts/{a['id']}/zip", out=f)
            with zipfile.ZipFile(archive) as z:
                for m in z.infolist():
                    name = Path(m.filename).name
                    if name.endswith((".whl", ".dmg", ".zip", ".tar.gz")) and name not in wanted:
                        others.add(name)
                    if name in wanted:
                        if name in files:
                            sys.exit(f"{name} is there twice")
                        files[name] = tmp / name
                        with z.open(m) as src, open(files[name], "wb") as dst:
                            while block := src.read(1 << 20):
                                dst.write(block)
            archive.unlink()
        if missing := wanted - files.keys():
            # e.g. another manylinux_2_* of the wheel for Linux: buildDist.py takes it from the programs
            sys.exit(f"The runs have no {', '.join(sorted(missing))}\nOther packages of the runs: "
                     f"{', '.join(sorted(others)) or 'none'}\nIf only a name has changed, change it in {PAGE.name}.")
        sums = "".join(f"{hashlib.sha256(files[n].read_bytes()).hexdigest()}  {n}\n" for n in sorted(files))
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
