#!/usr/bin/env python3
"""Verify the built module zip: contents, modes, version."""
import sys
import zipfile

REQUIRED = {
    "module.prop", "customize.sh", "service.sh", "post-fs-data.sh",
    "uninstall.sh", "action.sh", "bin/autousb.sh", "bin/autousbctl",
    "bin/autousbd.sh", "config/autousb.conf", "webroot/index.html",
    "META-INF/com/google/android/update-binary",
}
EXEC = {
    "customize.sh", "service.sh", "post-fs-data.sh", "uninstall.sh", "action.sh",
    "bin/autousb.sh", "bin/autousbctl", "bin/autousbd.sh",
    "META-INF/com/google/android/update-binary",
}
FORBIDDEN_PREFIX = ("webui/", "payload/", "node_modules/")


def fail(msg):
    print("FAIL:", msg)
    return 1


def main(path):
    bad = 0
    with zipfile.ZipFile(path) as z:
        names = set(z.namelist())

        missing = sorted(REQUIRED - names)
        if missing:
            bad += fail("missing: " + ", ".join(missing))

        for name in sorted(names):
            if name.startswith(FORBIDDEN_PREFIX):
                bad += fail(f"unexpected file in archive: {name}")

        for name in sorted(EXEC & names):
            mode = (z.getinfo(name).external_attr >> 16) & 0o777
            if mode != 0o755:
                bad += fail(f"{name}: mode {oct(mode)}, expected 0o755")

        if "webroot/index.html" in names and z.getinfo("webroot/index.html").file_size < 100_000:
            bad += fail("webroot/index.html looks empty (was the WebUI rebuilt?)")

        prop = z.read("module.prop").decode("utf-8", "replace")
        version = next((l.split("=", 1)[1] for l in prop.splitlines()
                        if l.startswith("version=")), "")
        if not version:
            bad += fail("module.prop has no version=")
        elif version not in path:
            bad += fail(f"zip name does not match version {version}")

        corrupt = z.testzip()
        if corrupt:
            bad += fail(f"corrupt entry: {corrupt}")

    if not bad:
        print(f"OK: {path}")
    return 0 if not bad else 1


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: check_zip.py <zip>", file=sys.stderr)
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
