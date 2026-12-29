"""Unpacks the finished packages in Cmpl2/dist/out as a user does and checks them: python check_packages.py <out> <build>."""
import os, re, shutil, subprocess, sys, tempfile, zipfile
from pathlib import Path

out, build = Path(sys.argv[1]).resolve(), sys.argv[2]
win, mac = os.name == 'nt', sys.platform == 'darwin'
signed = os.environ.get('HAS_SIGNING') == 'true'
lines, bad = [], 0
tmp = Path(tempfile.mkdtemp(prefix='cmpl check ü '))
clean = {k: v for k, v in os.environ.items() if k not in ('CMPLHOME', 'PYTHONPATH', 'PYTHONDONTWRITEBYTECODE')}
MODEL = "variables:\n  x: real[0..];\n  y: real[0..];\nobjectives:\n  3*x + 2*y -> max;\nconstraints:\n  x + y <= 4;\n  x <= 3;\n"


def say(ok, text):
    global bad
    bad += not ok
    lines.append(('ok: ' if ok else 'BAD: ') + text)
    print(lines[-1], flush=True)


def call(*cmd, cwd=None):
    r = subprocess.run([str(c) for c in cmd], cwd=cwd, env=clean, stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return r.returncode, r.stdout.decode('utf-8', 'replace')


def one(pattern):
    found = sorted(out.glob(pattern))
    say(len(found) == 1, f'{pattern}: ' + (', '.join(f'{f.name} ({f.stat().st_size / 1e6:.1f} MB)' for f in found) or 'missing'))
    return found[0] if found else None


def unpack(f, name):
    dest = tmp / name
    dest.mkdir()
    if f.name.endswith('.tar.gz'):
        call('tar', 'xzf', f, '-C', dest)
    elif mac:
        call('ditto', '-x', '-k', f, dest)
    else:
        zipfile.ZipFile(f).extractall(dest)
    return next(d for d in dest.iterdir() if d.is_dir())


def runtime(root, what):
    say((root / 'doc/cmpl-manual.html').is_file(), f'{what}: manual')
    rest = [p.name for p in root.rglob('*') if p.name.startswith('cmplShell') or p.name in ('pyCmpl', 'pycmpl-manual.html')]
    say(not rest, f'{what}: no terminal and no pyCMPL' + (f', found {rest}' if rest else ''))
    model = tmp / f'model {what}'
    model.mkdir()
    (model / 'smoke.cmpl').write_text(MODEL)
    cmpl = root / ('cmpl.bat' if win else 'cmpl')
    version = re.search(r'CMPL version: *(.*)', call(cmpl, '-v', cwd=model)[1])
    version = version[1].strip() if version else 'unknown'
    say(build in version, f'{what}: CMPL {version}')
    for solver in ('highs', 'scip'):
        text = call(cmpl, 'smoke.cmpl', '-solver', solver, cwd=model)[1]
        value = re.search(r'Objective value\s+([\d.]+)', text)
        say(bool(value) and value[1] == '11', f'{what}: {solver} {value[1] if value else text[-300:]}')


def notarized(f, what):
    code, text = call('codesign', '--verify', '--strict', '--check-notarization', '-R=notarized', f)
    say(code == 0, f'{what}: signed and notarized' + ('' if code == 0 else ' ' + text[-200:]))


# Cmpl Studio
studio = one('CmplStudio-*.dmg' if mac else 'CmplStudio-*.zip' if win else 'CmplStudio-*.tar.gz')
if studio and mac:
    mount = tmp / 'dmg'
    call('hdiutil', 'attach', '-nobrowse', '-readonly', '-mountpoint', mount, studio)
    app = tmp / 'Cmpl Studio.app'
    call('ditto', mount / app.name, app)
    call('hdiutil', 'detach', mount)
    runtime(app / 'Contents/Resources/cmpl', 'Cmpl Studio')
    say(call('codesign', '--verify', '--deep', '--strict', app)[0] == 0, 'Cmpl Studio: signature valid after the use of CMPL')
    if signed:
        for f in (studio, app):
            say(call('xcrun', 'stapler', 'validate', f)[0] == 0, f'{f.name}: ticket of the notarization')
        text = call('spctl', '-a', '-t', 'exec', '-vv', app)[1]
        say('accepted' in text and 'Notarized Developer ID' in text, 'Cmpl Studio: accepted by Gatekeeper')
elif studio:
    root = unpack(studio, 'studio')
    say((root / 'Cmpl Studio' / ('Cmpl Studio' + ('.exe' if win else ''))).is_file(), 'Cmpl Studio: program')
    runtime(root, 'Cmpl Studio')

# CMPL for the command line; Cmpl-core is not built here
cmpl = one('Cmpl-*.tar.gz' if not (win or mac) else 'Cmpl-*.zip')
if cmpl:
    root = unpack(cmpl, 'cmpl')
    runtime(root, 'CMPL')
    if mac:
        say(True, 'CMPL: ' + call('lipo', '-archs', root / 'bin/cmpl')[1].strip())
        if signed:
            for f in (root / 'bin/cmpl', root / 'Thirdparty/Highs/highs', root / 'Thirdparty/Scip/bin/scip'):
                notarized(f, 'CMPL ' + f.name)

# pyCmpl with pip in a new environment
wheel = one('pycmpl-*.whl')
if wheel:
    call(sys.executable, '-m', 'venv', tmp / 'venv')
    python = tmp / 'venv' / ('Scripts/python.exe' if win else 'bin/python')
    code, text = call(python, '-m', 'pip', 'install', '--no-index', wheel)
    say(code == 0, 'pyCMPL: pip install' + ('' if code == 0 else ' ' + text[-300:]))
    model = tmp / 'model pyCMPL'
    model.mkdir()
    (model / 'smoke.cmpl').write_text(MODEL)
    (model / 'run.py').write_text("import pyCmpl\nfrom importlib.metadata import version\nm = pyCmpl.Cmpl('smoke.cmpl')\nm.solve()\n"
                                  "print('RESULT', version('pyCmpl'), m.solution.value, 'venv' in pyCmpl.cmplBinary())\n")
    text = call(python, 'run.py', cwd=model)[1]
    result = re.search(r'RESULT (\S+) (\S+) (\S+)', text)
    say(bool(result) and float(result[2]) == 11 and result[3] == 'True', 'pyCMPL: ' + (result[0] if result else text[-400:]))

shutil.rmtree(tmp, ignore_errors=True)
text = '\n'.join(lines).replace('%', '%25').replace('\r', '').replace('\n', '%0A')
print(f"::notice title=packages {os.environ.get('NAME', '')}::{text}")
sys.exit(bool(bad))
