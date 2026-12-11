#!/bin/sh
# Runs the tests. With full Xcode selected plain `swift test` is enough; with
# only the command line tools the test framework has to be pointed at.
set -e
cd "$(dirname "$0")/.."
DEV="$(xcode-select -p)"
FW="$DEV/Library/Developer/Frameworks"
if [ -d "$FW/Testing.framework" ] && [ ! -d "$DEV/Platforms" ]; then
  exec swift test \
    -Xswiftc -F"$FW" -Xlinker -F"$FW" -Xlinker -rpath -Xlinker "$FW" \
    -Xlinker -rpath -Xlinker "$DEV/Library/Developer/usr/lib" \
    -Xswiftc -plugin-path -Xswiftc "$DEV/usr/lib/swift/host/plugins/testing" "$@"
fi
exec swift test "$@"
