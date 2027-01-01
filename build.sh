#!/bin/zsh
# Builds Siliwave for a Mac with Apple Silicon. Needs only the Command Line Tools of Xcode.
#   ./build.sh        dist/Siliwave.app
#   ./build.sh dmg    dist/Siliwave-<version>.dmg with its SHA-256
#   ./build.sh test   the checks that leave the screen alone (sound, picture, settings, engine, window)
#   ./build.sh key    once: a signature of your own, so that macOS keeps the permissions of the app after an update
set -euo pipefail
cd "${0:A:h}"
[[ "${1:-}" == (|dmg|test|key) ]] || { echo "Unknown: $1"; exit 64; }
keychain="$HOME/Library/Keychains/siliwave-signing.keychain-db"
if [[ "${1:-}" == key ]]; then
    [[ ! -e "$keychain" ]] || { echo "There is one already: $keychain"; exit 1; }
    t=$(mktemp -d); password=$(openssl rand -hex 24)
    trap 'rm -rf "$t"; [[ -n "${made:-}" ]] || security delete-keychain "$keychain" 2>/dev/null || true' EXIT
    trap 'exit 130' INT TERM  # nothing half made is left
    printf '%s\n' '[req]' 'distinguished_name=dn' 'x509_extensions=v3' 'prompt=no' '[dn]' 'CN=Siliwave' '[v3]' \
        'basicConstraints=critical,CA:false' 'keyUsage=critical,digitalSignature' 'extendedKeyUsage=critical,codeSigning' > "$t/conf"
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout "$t/key" -out "$t/cert" -days 7300 -config "$t/conf" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$t/key" -in "$t/cert" -out "$t/p12" -passout "pass:$password"
    security create-keychain -p "$password" "$keychain"
    security set-keychain-settings "$keychain"  # does not lock itself in the middle of a build
    security import "$t/p12" -f pkcs12 -k "$keychain" -P "$password" -T /usr/bin/codesign > /dev/null
    security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" > /dev/null
    # The password lies in the login keychain; only this script needs it.
    security add-generic-password -U -a siliwave -s siliwave-signing -w "$password"
    made=1; echo "Done: $keychain. Keep it: with another key macOS asks for the permissions anew."; exit
fi
mkdir -p build dist
flags=(-O -wmo -target arm64-apple-macosx15.0)

if [[ "${1:-}" == test ]]; then
    swiftc $flags src/*.swift checks/*.swift -o build/checks -suppress-warnings
    swiftc $flags checks/cover/main.swift -o build/cover
    swiftc $flags checks/pond/main.swift -o build/pond
    rm -f build/*.code(N)
    for part in shell cfg engine match base; do  # each part by itself, together they are faster
        ( code=0; build/checks ${part:#base} > build/$part.log 2>&1 || code=$?; echo $code > build/$part.code ) &
    done; wait
    bad=0
    for part in shell cfg engine match base; do
        code=$(<build/$part.code)
        echo "$part: code $code, $(tail -1 build/$part.log)"
        [[ $code == 0 ]] || { bad=1; grep "НЕ СОВПАЛО" build/$part.log || true; }
    done
    exit $bad
fi

version=$(sed -n 's/^let appVersion = "\(.*\)"/\1/p' src/appui.swift)
app=dist/Siliwave.app
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc $flags -module-name Siliwave src/*.swift app/main.swift -o "$app/Contents/MacOS/Siliwave" -suppress-warnings
strip -S -x "$app/Contents/MacOS/Siliwave"
sed "s/VERSION/$version/" Info.plist > "$app/Contents/Info.plist"; plutil -lint -s "$app/Contents/Info.plist"
cp -R assets/ LICENSE THIRD-PARTY.md "$app/Contents/Resources/"
! grep -rlF "$HOME" "$app" || { echo "The folder of the user is inside the app"; exit 1; }

# Not a Developer ID: macOS asks to confirm the first launch, see README.
if [[ -e "$keychain" ]]; then
    security unlock-keychain -p "$(security find-generic-password -a siliwave -s siliwave-signing -w)" "$keychain"
    identity=$(security find-identity -p codesigning "$keychain" | awk '/"Siliwave"/ { print $2; exit }')
    codesign --force --keychain "$keychain" --sign "$identity" "$app"
else
    echo "WARNING: no key of your own, macOS will ask for the permissions after this update. See ./build.sh key"
    codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"
if [[ "${1:-}" == dmg ]]; then
    t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
    cp -R "$app" "$t/"; ln -s /Applications "$t/Applications"
    hdiutil create -quiet -volname Siliwave -srcfolder "$t" -format ULMO -ov "dist/Siliwave-$version.dmg"
    rm -rf "$app"  # it is in the .dmg; a second copy would only turn up in Spotlight
    (cd dist && shasum -a 256 "Siliwave-$version.dmg" | tee "Siliwave-$version.dmg.sha256")
fi
