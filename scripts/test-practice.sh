#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# This optional check needs a logged-in macOS desktop. It builds the board
# with a local test sink, without the app entry point or a camera start action.
build="$(mktemp -d "${TMPDIR:-/tmp}/stark-practice.XXXXXXXX")"
trap 'rm -rf "$build"' EXIT
flags=(-swift-version 5 -whole-module-optimization -parse-as-library -warnings-as-errors)
swiftc "${flags[@]}" -module-name StarkCore -emit-module -emit-module-path "$build/StarkCore.swiftmodule" \
    -emit-object Sources/StarkCore/*.swift -o "$build/core.o"
sources=()
for file in Sources/StarkSolutions/*.swift; do
    if [[ "$file" != */StarkApp.swift ]]; then sources+=("$file"); fi
done
swiftc "${flags[@]}" -I "$build" "$build/core.o" "${sources[@]}" scripts/PracticeCheck.swift -o "$build/PracticeCheck"
"$build/PracticeCheck"
