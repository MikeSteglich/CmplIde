#!/usr/bin/env python3
"""Puts the packages of one or more runs of "Desktop builds" into the folder /download/ of the website, or into any folder.

    tool/fetchPackages.py --run 123456789 --check
    tool/fetchPackages.py --run 123456789 --to ~/Downloads/cmpl
    tool/fetchPackages.py --run 123456789 --to root@server:/var/www/cmplserver_site/download/

If the systems were built in several runs, give all of them: --run 123 456 789. A run has the packages of the systems
whose build and tests were successful. All four systems of a product are necessary, each in the same version and only
once. The website and pip take the newest version from the names of the files, older ones may stay in the folder.

--check only compares the names and downloads nothing. Needs the program gh, signed in, and rsync for a server."""

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

RUNS = "repos/MikeSteglich/CmplIde/actions"
VERSION = r"(\d+\.\d+\.\d+)"
# names as in Cmpl2/dist/buildDist.py; a wheel names the oldest system it runs on
SYSTEMS = {"macOS arm64": ("macos-arm64", r"macosx_\w+_arm64"), "macOS Intel": ("macos-x86_64", r"macosx_\w+_x86_64"),
           "Windows": ("windows-x86_64", "win_amd64"), "Linux": ("linux-x86_64", r"manylinux_\w+_x86_64")}
PRODUCTS = {
    "Cmpl Studio": lambda name, wheel: rf"CmplStudio-{VERSION}-{name}\.{'dmg' if 'macos' in name else 'zip'}",
    "CMPL": lambda name, wheel: rf"Cmpl-{VERSION}-{name}\.zip",
    "pyCMPL": lambda name, wheel: rf"pycmpl-{VERSION}-py3-none-{wheel}\.whl",
}


def api(path, out=None):
    """answer of the GitHub API, or its content written into the file out"""
    res = subprocess.run(["gh", "api", path], stdout=out or subprocess.PIPE, stderr=subprocess.PIPE)
    if res.returncode != 0:
        sys.exit(f"gh api {path}\n{res.stderr.decode()}")
    return None if out else json.loads(res.stdout)


def choose(artifacts):
    """the artifact of each product and system, from pairs of run and artifact"""
    chosen, problems = [], []
    for product, pattern in PRODUCTS.items():
        versions = set()
        for system, names in SYSTEMS.items():
            found = [(run, a, m[1]) for run, a in artifacts if (m := re.fullmatch(pattern(*names), a["name"]))]
            if len(found) == 1:
                run, a, version = found[0]
                versions.add(version)
                chosen.append((run, a))
                if a["expired"]:
                    problems.append(f"{a['name']}: GitHub has already deleted it")
            elif found:
                problems.append(f"{product} for {system} is there {len(found)} times: "
                                + ", ".join(f"{a['name']} in {run}" for run, a, _ in found))
            else:
                problems.append(f"{product} for {system} is missing")
        if len(versions) > 1:
            problems.append(f"{product} has different versions: {', '.join(sorted(versions))}")
    if problems:
        sys.exit("\n".join(problems))
    return chosen


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--run", required=True, nargs="+", help="numbers of the runs in CmplIde, from their addresses")
    ap.add_argument("--to", help="folder, or user@server:/folder")
    ap.add_argument("--sudo", action="store_true",
                    help="the user of the server writes with sudo (without asking for a password), the folder belongs to root")
    ap.add_argument("--check", action="store_true", help="only check whether the runs have all packages")
    args = ap.parse_args()
    if not (args.to or args.check):
        ap.error("--to or --check is necessary")

    artifacts = []
    for run in dict.fromkeys(args.run):
        if (status := api(f"{RUNS}/runs/{run}")["status"]) != "completed":
            sys.exit(f"Run {run} is not finished: {status}")
        artifacts += [(run, a) for a in api(f"{RUNS}/runs/{run}/artifacts?per_page=100")["artifacts"]]
    chosen = choose(artifacts)
    for run, a in chosen:
        print(f"{run}: {a['name']} ({a['size_in_bytes'] / 1e6:.0f} MB)")
    if args.check:
        print("All packages are there, nothing was downloaded (--check)")
        return

    remote = re.match(r"[^/]+:", args.to)
    with tempfile.TemporaryDirectory() as tmp:
        for _, a in chosen:
            print("download", a["name"], flush=True)
            file = Path(tmp, a["name"])
            with open(file, "wb") as f:
                api(f"{RUNS}/artifacts/{a['id']}/zip", out=f)  # the file itself, it is not packed again
            if a["digest"] != f"sha256:{hashlib.sha256(file.read_bytes()).hexdigest()}":
                sys.exit(f"{a['name']}: the download is not the file of the run")
            file.chmod(0o644)  # the web server has to read it
        # only when all are there; a file gets its name when it is complete
        files = [Path(tmp, a["name"]) for _, a in chosen]
        if remote:
            command = ["rsync", "-pt", "--progress", *(["--rsync-path=sudo rsync"] if args.sudo else []), *files,
                       args.to.rstrip("/") + "/"]
            if subprocess.run(command).returncode != 0:
                sys.exit("rsync failed, not all packages are in the folder")
        else:
            target = Path(args.to).expanduser()
            target.mkdir(parents=True, exist_ok=True)
            for file in files:
                shutil.copy(file, target / f".{file.name}")
                (target / f".{file.name}").replace(target / file.name)
    print(f"{len(files)} packages in {args.to}")


if __name__ == "__main__":
    main()
