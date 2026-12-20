#!/usr/bin/env python3
"""Offline checks and the release zip for Forever Co-Tank Glow.

    python tools/check.py             # TOC checks, release-version self-test, Lua 5.1 test suite
    python tools/check.py zip [X.Y.Z] # also builds dist/ForeverCoTankGlow-v<version>.zip

The Lua tests run in the real Lua 5.1 bundled with lupa (pip install lupa), the version WoW uses.
"""
import os
import re
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NAME = "ForeverCoTankGlow"
ADDON = os.path.join(ROOT, NAME)
TOC = os.path.join(ADDON, NAME + ".toc")
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

errors = []


def expect(cond, msg):
    if not cond:
        errors.append(msg)


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read().replace("\r", "")


def toc():
    meta, files = {}, []
    for line in read(TOC).splitlines():
        m = re.match(r"^## (\w+): *(.*)$", line)
        if m:
            meta[m.group(1)] = m.group(2).strip()
        elif line.strip() and not line.startswith("#"):
            files.append(line.strip().replace("\\", "/"))
    return meta, files


def version():
    return toc()[0].get("Version")


def check_toc():
    meta, files = toc()
    expect(meta.get("Interface") == "16001", f"TOC Interface is {meta.get('Interface')}, not 16001 (Forever)")
    expect(meta.get("AllowLoadGameType") == "forever", "TOC AllowLoadGameType is not forever")
    expect("SavedVariables" not in meta, "TOC has account-wide SavedVariables; settings are per character")
    expect(meta.get("SavedVariablesPerCharacter") == "ForeverCoTankGlowCharDB",
           "TOC SavedVariablesPerCharacter is not ForeverCoTankGlowCharDB")
    for key in ("Title", "Author", "Notes"):
        expect(meta.get(key), f"TOC has no {key}")
    expect(re.match(r"^\d+\.\d+\.\d+$", meta.get("Version", "")), "TOC Version is not x.y.z")
    for rel in files:
        expect(os.path.exists(os.path.join(ADDON, rel)), f"TOC lists {rel}, which does not exist")
    for dirpath, _, names in os.walk(ADDON):
        for fn in names:
            if fn.endswith(".lua"):
                rel = os.path.relpath(os.path.join(dirpath, fn), ADDON).replace(os.sep, "/")
                expect(rel in files, f"{rel} is not in the TOC")
    # The test harness loads exactly the files the TOC loads, in TOC order.
    harness = read(os.path.join(ROOT, "tests", "harness.lua"))
    m = re.search(r"H\.ADDON_FILES = \{([^}]*)\}", harness)
    listed = re.findall(r'"([^"]+)"', m.group(1)) if m else None
    expect(listed == files, f"tests/harness.lua H.ADDON_FILES {listed} differs from the TOC files {files}")
    m = re.search(r'^ns\.VERSION = "([^"]+)"', read(os.path.join(ADDON, "Glow.lua")), re.M)
    expect(m and m.group(1) == meta.get("Version"), "ns.VERSION in Glow.lua differs from the TOC Version")


def check_release_version():
    from release_version import next_version
    cases = [
        (("0.1.0", []), "0.1.1"),
        (("0.1.0", ["v0.1.4", "v0.1.10", "vX"]), "0.1.11"),
        (("0.2.0", ["v0.1.7"]), "0.2.0"),
        (("0.1.0", ["v0.1.3"], ["v0.1.3"]), None),
    ]
    for args, want in cases:
        got = next_version(*args)
        expect(got == want, f"next_version{args} = {got!r}, expected {want!r}")


def run_lua_tests():
    from lupa import lua51
    rt = lua51.LuaRuntime()
    cwd = os.getcwd()
    os.chdir(ROOT)
    try:
        # tests/run.lua calls os.exit(1) on failure; report through a flag instead.
        rt.execute("os.exit = function(code) TEST_EXIT = code end")
        rt.execute(read(os.path.join(ROOT, "tests", "run.lua")))
        code = rt.globals().TEST_EXIT
    finally:
        os.chdir(cwd)
    ok = code is None or code is True or (not isinstance(code, bool) and code == 0)
    expect(ok, f"Lua tests failed (os.exit({code}))")


def check():
    check_toc()
    check_release_version()
    if not errors:
        run_lua_tests()
    for e in errors:
        print("ERROR:", e)
    return not errors


def build_zip(dist=None, release=None):
    """dist/ForeverCoTankGlow-v<version>.zip with ForeverCoTankGlow/ at the top (unzip straight into AddOns).
    release: the version of a release (tools/release_version.py); the zipped .toc gets it as its ## Version."""
    dist = dist or os.path.join(ROOT, "dist")
    os.makedirs(dist, exist_ok=True)
    path = os.path.join(dist, f"{NAME}-v{release or version()}.zip")
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for dirpath, dirs, files in os.walk(ADDON):
            dirs[:] = sorted(d for d in dirs if not d.startswith("."))
            for fn in sorted(files):
                if fn.startswith("."):
                    continue
                full = os.path.join(dirpath, fn)
                arc = os.path.relpath(full, ROOT).replace(os.sep, "/")
                if release and full == TOC:
                    text, n = re.subn(r"^## Version: .*$", f"## Version: {release}", read(full), count=1, flags=re.M)
                    assert n == 1, "no ## Version line in the .toc"
                    z.writestr(arc, text)
                    continue
                z.write(full, arc)
        z.write(os.path.join(ROOT, "LICENSE"), f"{NAME}/LICENSE")
    return path


def main(argv):
    if not check():
        return 1
    if argv[:1] == ["zip"]:
        print("built", build_zip(release=argv[1] if len(argv) > 1 and argv[1] else None))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
