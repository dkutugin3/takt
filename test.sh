#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
build="${1:-$PWD/build}"
mkdir -p "$build"
build="$(cd "$build" && pwd)"
flags=(-swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$build/modules" -whole-module-optimization -O -import-objc-header Sources/Native.h)
swiftc "${flags[@]}" Sources/{Temperature,Metrics}.swift Tests/Check.swift -o "$build/check"
"$build/check"
swiftc "${flags[@]}" Sources/{Temperature,Metrics,Processes}.swift Tests/CheckProcesses.swift -o "$build/checkprocesses"
"$build/checkprocesses"
if [[ "${2:-}" == "--ui" ]]; then
    swiftc "${flags[@]}" Sources/{Bar,Temperature,Metrics,Dashboard,Processes,ProcessPanel,Takt}.swift Tests/Interface.swift -o "$build/TaktInterfaceCheck"
    "$build/TaktInterfaceCheck" "$build"
fi
