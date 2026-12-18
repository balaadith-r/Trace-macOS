#!/bin/bash
# Runs the unit tests without Xcode.
# Swift Testing ships with the Command Line Tools but isn't on the default search path.
set -euo pipefail
cd "$(dirname "$0")"

DEV=/Library/Developer/CommandLineTools/Library/Developer
F="$DEV/Frameworks"
L="$DEV/usr/lib"

swift test \
    -Xswiftc -F -Xswiftc "$F" \
    -Xlinker -F -Xlinker "$F" \
    -Xlinker -rpath -Xlinker "$F" \
    -Xlinker -rpath -Xlinker "$L" \
    "$@"
