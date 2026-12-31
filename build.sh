#!/bin/zsh
# Builds Siliwave for a Mac with Apple Silicon. Needs only uv (brew install uv).
#   ./build.sh        dist/Siliwave.app
#   ./build.sh dmg    dist/Siliwave-<version>.dmg with its SHA-256
#   ./build.sh test   lint and all the tests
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
if [[ "${1:-}" == test ]]; then
    uv run ruff check src/wowfish/gui src/wowfish/brand.py --select F,I,E9
    exec uv run pytest -q
fi
version=$(sed -n 's/^VERSION = "\(.*\)".*/\1/p' src/wowfish/brand.py); app="dist/Siliwave.app"

# The ready OpenCV package carries ffmpeg with x264, which is under the GPL and is not needed here.
# So the app gets its own build of the three parts it uses; that is done only once.
export UV_PROJECT_ENVIRONMENT="$PWD/build/venv" UV_PYTHON=3.13
opencv=5.0.0; mkdir -p build
uv sync -q --group dev --no-install-package opencv-python-headless --inexact
python="$UV_PROJECT_ENVIRONMENT/bin/python"
if ! "$python" -c "import cv2, sys; sys.exit(cv2.__version__ != '$opencv')" 2>/dev/null; then
    uv pip install -q --python "$python" cmake ninja
    [[ -d build/opencv ]] || git clone -q --depth 1 --branch "$opencv" https://github.com/opencv/opencv build/opencv
    path=("$UV_PROJECT_ENVIRONMENT/bin" $path)
    cmake -S build/opencv -B build/opencv-build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
        -DBUILD_LIST=core,imgproc,imgcodecs,python3 -DBUILD_SHARED_LIBS=OFF -DPYTHON3_EXECUTABLE="$python" \
        -DWITH_FFMPEG=OFF -DWITH_AVFOUNDATION=OFF -DWITH_OPENEXR=OFF -DWITH_JASPER=OFF -DWITH_OPENJPEG=OFF -DWITH_TIFF=OFF \
        -DWITH_WEBP=OFF -DWITH_AVIF=OFF -DWITH_JPEG=OFF -DBUILD_PNG=ON -DBUILD_ZLIB=ON -DWITH_PROTOBUF=OFF -DWITH_OPENCL=OFF \
        -DWITH_ITT=OFF -DBUILD_TESTS=OFF -DBUILD_PERF_TESTS=OFF -DBUILD_opencv_apps=OFF > build/opencv.log
    cmake --build build/opencv-build --target opencv_python3 -j $(( $(sysctl -n hw.ncpu) / 2 )) >> build/opencv.log
    # The report about the build inside of it names folders of this Mac: the same length, other letters.
    "$python" - "$HOME" build/opencv-build/lib/python3/cv2*.so <<'PY'
import pathlib, sys, sysconfig
home, library = sys.argv[1].encode(), pathlib.Path(sys.argv[2])
clean = library.read_bytes().replace(home, b"/" + b"x" * (len(home) - 1))
pathlib.Path(sysconfig.get_path("platlib"), library.name).write_bytes(clean)
PY
    codesign --force --sign - "$("$python" -c 'import sysconfig; print(sysconfig.get_path("platlib"))')"/cv2*.so
fi
uv run --no-sync pytest -q  # the recognition gives the same with this build
"$python" - build/licenses <<'PY'
# The licenses ask to go with the program. PyInstaller and what only builds and tests stay out.
import importlib.metadata as m, pathlib, shutil, sys
out = pathlib.Path(sys.argv[1]); shutil.rmtree(out, ignore_errors=True); out.mkdir(parents=True)
shutil.copy(pathlib.Path(sys.base_prefix, "lib", "python3.13", "LICENSE.txt"), out / "Python.txt")
for name in ("numpy pyobjc-core pyobjc-framework-Cocoa SoundCard cffi pycparser typer rich markdown-it-py mdurl "
             "pygments shellingham platformdirs loguru mss tomlkit tomli-w annotated-doc pyinstaller").split():
    d = m.distribution(name)
    texts = [f for f in d.files or () if ".dist-info" in str(f) and any(w in f.name.upper() for w in ("LICEN", "COPYING", "NOTICE"))]
    text = "\n\n".join(d.locate_file(f).read_text(errors="replace") for f in texts)
    if text:
        (out / f"{name}.txt").write_text(text)
    elif not pathlib.Path("packaging/licenses", f"{name}.txt").exists():
        sys.exit(f"{name} has no license text; put it into packaging/licenses")
PY
"$python" - build/clean "$HOME" <<'PY'
import pathlib, sys, sysconfig
source = pathlib.Path(sys.base_prefix, "lib", "python3.13", sysconfig._get_sysconfigdata_name() + ".py")
out = pathlib.Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
(out / source.name).write_text(source.read_text().replace(sys.argv[2], "/builder"))
PY
PYTHONPATH="$PWD/build/clean" uv run --no-sync pyinstaller --clean --noconfirm --log-level WARN packaging/Siliwave.spec
rm -rf dist/Siliwave  # the same files outside of the app
find "$app" -name direct_url.json -delete  # it holds the folder of whoever has built the app
! grep -rlF "$HOME" "$app" || { echo "The folder of the user is inside the app"; exit 1; }
"$python" - "$app/Contents/MacOS/Siliwave" "$HOME" <<'PY'
import marshal, sys
from PyInstaller.archive.readers import CArchiveReader
# The modules are packed, grep does not see into them.
program, home = CArchiveReader(sys.argv[1]), sys.argv[2].encode()
packed = program.open_embedded_archive("PYZ.pyz")
bad = [n for n in packed.toc if home in marshal.dumps(packed.extract(n))]
sys.exit(f"The folder of the user is inside {bad}" if bad else 0)
PY
# Not a Developer ID: macOS asks to confirm the first launch, see README.
if [[ -e "$keychain" ]]; then
    security unlock-keychain -p "$(security find-generic-password -a siliwave -s siliwave-signing -w)" "$keychain"
    identity=$(security find-identity -p codesigning "$keychain" | awk '/"Siliwave"/ { print $2; exit }')
    codesign --force --deep --keychain "$keychain" --sign "$identity" "$app"
    echo "Signed with your own key"
else
    echo "WARNING: no key of your own, macOS will ask for the permissions after this update. See ./build.sh key"
    codesign --force --deep --sign - "$app"
fi; codesign --verify --deep --strict "$app"
"$app/Contents/MacOS/Siliwave" --version  # it opens, and every module of the window is there
if [[ "${1:-}" == dmg ]]; then
    t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
    cp -R "$app" "$t/"; ln -s /Applications "$t/Applications"
    hdiutil create -quiet -volname Siliwave -srcfolder "$t" -format ULMO -ov "dist/Siliwave-$version.dmg"
    rm -rf "$app"  # it is in the .dmg; a second copy would only turn up in Spotlight
    (cd dist && shasum -a 256 "Siliwave-$version.dmg" | tee "Siliwave-$version.dmg.sha256")
fi
