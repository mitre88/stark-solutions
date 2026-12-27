#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

seconds="${1:-6}"
rounds="${2:-1}"
if [[ ! "$rounds" =~ ^[1-5]$ || ! "$seconds" =~ ^([1-9]|[12][0-9]|30)$ ]]; then
    echo 'Usage: ./scripts/profile.sh [seconds per scenario, 1–30] [rounds, 1–5]' >&2
    exit 2
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/stark-profile.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
flags=(-swift-version 5 -O -whole-module-optimization -parse-as-library)
swiftc "${flags[@]}" -module-name StarkCore -emit-module -emit-module-path "$work/StarkCore.swiftmodule" \
    -emit-object Sources/StarkCore/*.swift -o "$work/StarkCore.o"
common=("${flags[@]}" -I "$work" "$work/StarkCore.o" Sources/StarkSolutions/Performance.swift scripts/Profile.swift)
swiftc "${common[@]}" Sources/StarkSolutions/CameraPipeline.swift -o "$work/current"

# A shallow checkout can still profile the new version without fetching history.
original=1e1bee05bd6530b6f42add14314321bb29896930
if git cat-file -e "$original^{commit}" 2>/dev/null; then
    git show "$original:Sources/StarkSolutions/CameraPipeline.swift" > "$work/Original.swift"
    swiftc "${common[@]}" -D ORIGINAL "$work/Original.swift" -o "$work/original"
else
    echo 'Original commit unavailable. Skipping the 0.1 analyzer.' >&2
fi
previous=f8090ca4da90a75d6cd4b6aaa3d3eff08d0bfe01
if git cat-file -e "$previous^{commit}" 2>/dev/null; then
    git show "$previous:Sources/StarkSolutions/CameraPipeline.swift" > "$work/Previous.swift"
    swiftc "${common[@]}" "$work/Previous.swift" -o "$work/previous"
else
    echo 'Previous commit unavailable. Skipping the 0.2 analyzer.' >&2
fi
for ((round=1; round<=rounds; round++)); do
    # Reverse alternating rounds to reduce ordering bias from other work on the Mac.
    if ((round % 2)); then
        cases=(original previous balanced hidden idle saver responsive)
    else
        cases=(responsive saver idle hidden balanced previous original)
    fi
    for scenario in "${cases[@]}"; do
        if [[ "$scenario" == original || "$scenario" == previous ]]; then
            [[ -x "$work/$scenario" ]] || continue
            "$work/$scenario" "$scenario" "$seconds" "$round"
        else
            "$work/current" "$scenario" "$seconds" "$round"
        fi
    done
done
