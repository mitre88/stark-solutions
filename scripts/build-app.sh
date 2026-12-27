#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -gt 1 || "${1:-}" = -* ]]; then
    echo "Usage: $0 [local-output-directory]" >&2
    exit 2
fi
output="${1:-dist}"
mkdir -p "$output"
# iCloud can add Finder metadata after codesign has returned successfully.
# Check the actual destination before compiling or moving an existing app.
synced="$(swift -e '
    import Foundation
    let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    print(FileManager.default.isUbiquitousItem(at: directory.resolvingSymlinksInPath()))
' "$output")"
if [[ "$synced" == true ]]; then
    echo "This output folder is managed by iCloud, which can invalidate the app signature." >&2
    echo "Choose a local folder, for example: ./scripts/build-app.sh ~/Applications" >&2
    exit 1
fi
work="$(mktemp -d "${TMPDIR:-/tmp}/stark.XXXXXXXX")"
destination="$output/Stark Solutions.app"
installed=false
cleanup() {
    if [[ "$installed" == false && -d "$work/previous.app" ]]; then
        if [[ -e "$destination" || -L "$destination" ]] || ! mv "$work/previous.app" "$destination"; then
            echo "Previous app preserved at $work/previous.app" >&2
            return
        fi
    fi
    rm -rf "$work"
}
trap cleanup EXIT
app="$work/Stark Solutions.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/App.iconset"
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
if [[ -e "$destination" || -L "$destination" ]]; then
    [[ ! -L "$destination" && "$(plutil -extract CFBundleIdentifier raw "$destination/Contents/Info.plist")" == io.github.mitre88.StarkSolutions ]] || {
        echo "An unrelated app is already at $destination" >&2
        exit 1
    }
    mv "$destination" "$work/previous.app"
fi
# File providers can add Finder metadata after a move, invalidating a
# previously valid bundle. Verify the actual destination before reporting success.
mv "$app" "$destination"
if ! codesign --verify --strict "$destination"; then
    mv "$destination" "$work/invalid.app"
    echo "Could not install the app. Try a local folder outside synced Documents or Desktop." >&2
    echo "Example: ./scripts/build-app.sh ~/Applications" >&2
    exit 1
fi
installed=true
echo "Built $destination"
