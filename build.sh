#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/Archives.noindex
stage=$(mktemp -d "${TMPDIR:-/tmp}/ClipShelf.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage"/ClipShelf.app/Contents/MacOS
mkdir -p "$stage/ClipShelf.app/Contents/Resources"
cp Resources/ClipShelf.icns "$stage/ClipShelf.app/Contents/Resources/"
cp AppInfo.plist "$stage"/ClipShelf.app/Contents/Info.plist
swiftc -module-cache-path build/ModuleCache main.swift Snippets.swift SnippetManager.swift Mixed.swift Recorder.swift History.swift Bookmarks.swift ChatPaste.swift Preview.swift Temporary.swift Documents.swift DocumentTests.swift -o "$stage"/ClipShelf.app/Contents/MacOS/ClipShelf
# Use ad hoc signing unless a certificate fingerprint is supplied.
identity="${CLIPSHELF_SIGN_IDENTITY:--}"
info="$stage/ClipShelf.app/Contents/Info.plist"
bundle=$(plutil -extract CFBundleIdentifier raw "$info")
config="$HOME/.config/ClipShelf/signing.conf"
out=build/Archives.noindex
if [[ "${1:-}" == "--release" ]]; then
    shift
    identity="-"
    out=build/Archives.noindex/Release
    mkdir -p "$out"
elif [[ -f "$config" ]]; then
    read -r bundle identity extra < "$config"
    [[ "$bundle" =~ ^[a-zA-Z0-9.-]+$ && "$identity" =~ ^[A-Fa-f0-9]{40}$ && -z "$extra" ]] || exit 1
    plutil -replace CFBundleIdentifier -string "$bundle" "$info"
    plutil -replace CFBundleURLTypes.0.CFBundleURLName -string "$bundle" "$info"
fi
codesign --force -s "$identity" "$stage"/ClipShelf.app
if [[ "$identity" != "-" ]]; then
    codesign --verify -R="identifier \"$bundle\" and certificate leaf = H\"$identity\"" "$stage"/ClipShelf.app
fi
codesign --verify --strict "$stage"/ClipShelf.app

if [[ $# -gt 0 ]]; then
    "$stage/ClipShelf.app/Contents/MacOS/ClipShelf" "$@"
fi
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$stage/ClipShelf.app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+$ ]]
archive="Build-$version.zip"
ditto -c -k --keepParent "$stage/ClipShelf.app" "$stage/$archive"
ditto -x -k "$stage/$archive" "$stage/check"
diff -qr "$stage/ClipShelf.app" "$stage/check/ClipShelf.app"
codesign --verify --strict "$stage/check/ClipShelf.app"
mv "$stage/$archive" "$out/$archive"
echo "$out/$archive"
