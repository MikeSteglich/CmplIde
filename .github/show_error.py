"""Shows the end of the build log, the failed tests and a model solved as the app does it as annotations of the run."""
import glob, os, re, subprocess, sys


def show(title, text):
    text = text.replace("\r", "").replace("%", "%25").replace("\n", "%0A")
    print(f"::error title={title}::{text}", flush=True)


root = os.environ["GITHUB_WORKSPACE"]
log = os.path.join(root, "build.log")
if not os.path.exists(log):
    sys.exit()
lines = open(log, encoding="utf-8", errors="replace").read().splitlines()
show("Output", "\n".join(l[:300] for l in lines[-45:]))

wanted = re.compile(r"^::group::\S* .*failed|\bExpected:|\bActual:|[Ee]xception:|_test\.dart line \d|\[E\]")
failed = []
for i, l in enumerate(lines):
    if wanted.search(l):
        failed.append(l[:300])
    elif re.search(r"\bActual:", lines[i - 1] if i else "") and l.strip():
        failed += [x[:300] for x in lines[i:i + 12] if x.strip()]
if failed:
    show("Failed tests", "\n".join(failed[:220]))

# output of hook/build.dart, flutter does not show it
for f in glob.glob(os.path.join(root, "CmplIde/.dart_tool/hooks_runner/**/stderr.txt"), recursive=True):
    text = open(f, encoding="utf-8", errors="replace").read().strip()
    if text:
        show("Native library", text[-6000:])

for home in glob.glob(os.path.join(root, "Cmpl2/dist/build/*/CmplStudio/app/cmpl")):
    binary = os.path.join(home, "bin", "cmpl.exe")
    if not os.path.exists(binary):
        continue
    folder = os.path.join(root, "CmplIde/test/data/transport")
    model = open(os.path.join(folder, "transport.cmpl"), "rb").read().replace(b"\r", b"")
    infeasible = b"var:\n x: integer[0..5];\nobj:\n x -> max;\ncon:\n x >= 7;\n"
    for title, text in (("Transport", model), ("Infeasible", infeasible)):
        try:
            r = subprocess.run(
                [binary, "transport.cmpl", "-data-stdin", "transport.cmpl", "-cmsg", "1", "-solution", "1"],
                cwd=folder, input=text, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120,
                env=dict(os.environ, CMPLHOME=home + os.sep))
            show(title, f"exit code {r.returncode}\n" + r.stdout.decode("utf-8", "replace")[-6000:])
        except Exception as e:
            show(title, repr(e))
