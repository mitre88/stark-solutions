#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d "${TMPDIR:-/tmp}/stark.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/Stark Solutions.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/App.iconset" dist
# Compile the two package targets as whole modules, for this Mac's architecture.
minimum="$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)"
flags=(-swift-version 5 -target "$(uname -m)-apple-macosx$minimum" -O -whole-module-optimization -parse-as-library)
swiftc "${flags[@]}" -module-name StarkCore -emit-module -emit-module-path "$work/StarkCore.swiftmodule" \
    -emit-object Sources/StarkCore/*.swift -o "$work/StarkCore.o"
swiftc "${flags[@]}" -module-name StarkSolutions -I "$work" "$work/StarkCore.o" \
    Sources/StarkSolutions/*.swift -o "$app/Contents/MacOS/StarkSolutions"
plutil -lint Resources/Info.plist
cp Resources/Info.plist "$app/Contents/"
swift scripts/icon.swift "$work/App.iconset"
iconutil -c icns "$work/App.iconset" -o "$app/Contents/Resources/StarkSolutions.icns"
codesign --force --sign "${CODE_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"

# Replace only our previous build. Never merge into an existing bundle.
destination="dist/Stark Solutions.app"
if [[ -e "$destination" ]]; then
    [[ ! -L "$destination" && "$(plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist")" == io.github.mitre88.StarkSolutions ]] || {
        echo "An unrelated app is already at $destination" >&2
        exit 1
    }
    mv "$destination" "$work/previous.app"
fi
mv "$app" "$destination"
echo "Built $destination"
