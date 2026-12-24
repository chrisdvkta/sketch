#!/bin/sh
# Build, package and install on the USB-attached iPad.
set -e
cd "$(dirname "$0")/.."
# Theos does not re-sign when only the entitlements change, so always start clean.
make clean
make stage
deb=$(python3 tools/deb.py)
tools/ipad.sh root 'cat > /tmp/sketch.deb && dpkg -i /tmp/sketch.deb; s=$?; rm -f /tmp/sketch.deb; exit $s' < "$deb"
