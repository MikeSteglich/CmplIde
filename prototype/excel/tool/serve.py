"""Serves build/web and runs cmpl for it. For tests on this computer only:
no API keys, no isolation. The browser sends the model and CmplData, never the Excel file."""
import http.server, json, os, re, subprocess, sys, tempfile

HOME = os.environ.get("CMPL_HOME", "")
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "web")
EXE = os.path.join(HOME, "bin", "cmpl.exe" if os.name == "nt" else "cmpl")
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8123


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a):
        super().__init__(*a, directory=ROOT)

    def do_POST(self):
        # only pages of this server may start cmpl
        if self.path != "/solve" or self.headers.get("Origin") not in (f"http://localhost:{PORT}", f"http://127.0.0.1:{PORT}"):
            return self.send_error(403)
        job = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        print("solve:", {k: len(v) for k, v in job.items()}, flush=True)
        model = re.sub(r"(?m)^[ \t]*%solver.*$", "", job["model"])
        model = re.sub(r"(?m)^[ \t]*%xlsdata", "%data", model, count=1)
        with tempfile.TemporaryDirectory() as d:
            for name, text in (("model.cmpl", model), ("model.cdat", job["cmplData"])):
                with open(os.path.join(d, name), "w", encoding="utf-8") as f:
                    f.write(text)
            try:
                r = subprocess.run([EXE, "model.cmpl", "-solver", "highs", "-solution", "model.csol"], cwd=d, timeout=60,
                                   capture_output=True, text=True, env={**os.environ, "CMPLHOME": HOME + os.sep})
                out = r.stdout + r.stderr
            except (OSError, subprocess.TimeoutExpired) as e:
                out = str(e)
            sol = os.path.join(d, "model.csol")
            answer = {"solution": open(sol, encoding="utf-8").read() if os.path.exists(sol) else None, "output": out}
        body = json.dumps(answer).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


print(f"http://localhost:{PORT}", flush=True)
http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
