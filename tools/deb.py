#!/usr/bin/env python3
"""Pack the staged app into a rootless .deb (replaces Theos's dm.pl, which needs extra Perl modules)."""
import io, pathlib, re, tarfile

root = pathlib.Path(__file__).resolve().parent.parent
stage = root / ".theos/_"
app = "/var/jb/Applications/Sketch.app"
if not (stage / "Applications/Sketch.app/Sketch").exists():
    raise SystemExit("Nothing staged: run `make stage` first")

control = (root / "control").read_text().replace("Architecture: iphoneos-arm\n", "Architecture: iphoneos-arm64\n")
version = re.search(r"^Version: (.+)$", control, re.M)[1]
scripts = {
    "control": (control, 0o644),
    "postinst": (f"#!/bin/sh\nuicache -p {app} || true\n", 0o755),
    "prerm": (f'#!/bin/sh\n[ "$1" = remove ] && uicache -u {app}\nexit 0\n', 0o755),
}


def archive(fill):
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:gz", format=tarfile.GNU_FORMAT) as tar:
        fill(tar)
    return buffer.getvalue()


def add_control(tar):
    for name, (text, mode) in scripts.items():
        info = tarfile.TarInfo("./" + name)
        info.size, info.mode = len(text.encode()), mode
        tar.addfile(info, io.BytesIO(text.encode()))


def add_data(tar):
    def own(info):
        info.uid = info.gid = 0
        info.uname, info.gname = "root", "wheel"
        info.mode = 0o755 if info.isdir() or info.mode & 0o100 else 0o644
        return info
    tar.add(stage / "Applications/Sketch.app", "." + app, filter=own)


out = root / f"packages/com.chrisdvkta.sketch_{version}_iphoneos-arm64.deb"
out.parent.mkdir(exist_ok=True)
with out.open("wb") as deb:
    deb.write(b"!<arch>\n")
    for name, data in (("debian-binary", b"2.0\n"), ("control.tar.gz", archive(add_control)),
                       ("data.tar.gz", archive(add_data))):
        deb.write(f"{name:<16}{0:<12}{0:<6}{0:<6}{'100644':<8}{len(data):<10}`\n".encode() + data)
        if len(data) % 2:
            deb.write(b"\n")
print(out)
