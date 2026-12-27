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
    echo 'Original commit unavailable. Profiling this version only.' >&2
fi
for ((round=1; round<=rounds; round++)); do
    # Reverse alternating rounds to reduce ordering bias from other work on the Mac.
    if ((round % 2)); then
        cases=(original balanced hidden idle saver responsive)
    else
        cases=(responsive saver idle hidden balanced original)
    fi
    for scenario in "${cases[@]}"; do
        if [[ "$scenario" == original ]]; then
            [[ -x "$work/original" ]] || continue
            "$work/original" original "$seconds" "$round"
        else
            "$work/current" "$scenario" "$seconds" "$round"
        fi
    done
done
