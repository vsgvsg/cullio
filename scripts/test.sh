#!/bin/bash
# Runs the tests. The Command Line Tools keep the Testing macros where SwiftPM doesn't look for them.
set -euo pipefail
cd "$(dirname "$0")/.."

flags=()
tools=$(xcode-select -p)
if [ -d "$tools/usr/lib/swift/host/plugins/testing" ]; then
    flags=(-Xswiftc -plugin-path -Xswiftc "$tools/usr/lib/swift/host/plugins/testing")
fi
swift test --scratch-path .build/test ${flags[@]+"${flags[@]}"} "$@"
