#!/usr/bin/env bash
# Build from a clean Git revision, leaving editor presets and local work intact.
set -euo pipefail
cd "$(dirname "$0")/.."
code="${1:-}"
if ! [[ "$code" =~ ^[1-9][0-9]{0,9}$ ]] || ((code > 2100000000)); then
    echo "Usage: tools/android.sh VERSION_CODE [GIT_REVISION]" >&2
    exit 2
fi
revision="$(git rev-parse --verify "${2:-HEAD}^{tree}")"
export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 17)}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/build-tools/36.1.0:$PATH"
keys="$HOME/Library/Application Support/SideSkate/Android"
godot="$(python3 tools/godot.py)"
out="$PWD/build/android"
mkdir -p "$out"
touch build/.gdignore
stage="$(mktemp -d "$out/.export-XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
git archive "$revision" | tar -x -C "$stage"
cd "$stage"

# Use GLES for these Android exports only. The Vulkan backend can present
# a black screen on Android virtual devices with software graphics.
sed -i '' '/^\[rendering\]$/a\
renderer/rendering_method.mobile="gl_compatibility"
' project.godot
./tools/check.sh tests
for format in apk aab; do
    "$godot" --headless --path . --script res://tools/verification/prepare_export.gd \
        -- "$format" "$code" "$PWD/export_presets.cfg"
    set --
    if [[ "$format" == aab ]]; then set -- --install-android-build-template; fi
    "$godot" --headless --path . "$@" --export-release Android "$PWD/unsigned.$format"
done

apk="SideSkate-1.0.$code.apk"
aab="SideSkate-1.0.$code.aab"
SSKEY="$(security find-generic-password -a sideskate -s SideSkate-Android-direct -w)" \
    apksigner sign --ks "$keys/direct.p12" --ks-key-alias sideskate --ks-pass env:SSKEY --out "$apk" unsigned.apk
apksigner verify --verbose "$apk"
if ! aapt dump permissions "$apk" | grep -q "name='android.permission.INTERNET'"; then
    echo "Missing Android internet permission for Daily Spot rankings" >&2
    exit 1
fi
SSKEY="$(security find-generic-password -a sideskate -s SideSkate-Android-upload -w)" \
    jarsigner -keystore "$keys/upload.p12" -storepass:env SSKEY -signedjar "$aab" unsigned.aab sideskate
jarsigner -verify "$aab"
python3 - "$apk" "$aab" <<'PY'
import sys
from pathlib import Path
from zipfile import ZipFile

levels = {str(p): p.read_bytes() for p in Path("levels").rglob("*.ssk") if not p.name.startswith("_")}
for package, prefix in zip(sys.argv[1:], ("assets/", "assetPackInstallTime/assets/")):
    with ZipFile(package) as z:
        files = {p[len(prefix):] for p in z.namelist() if p.startswith(prefix)}
        bundled = {p: z.read(prefix + p) for p in files if p.endswith(".ssk")}
        required = {"project.binary", "assets.sparsepck", "assets/shaders/park_sky.gdshader",
                    "assets/shaders/skyline.gdshaderinc", "assets/street/waterfront.gdshader"}
        if not levels or bundled != levels or not required <= files:
            raise SystemExit(f"Incomplete release or unexpected levels in {package}")
        print(f"{package} verified {len(levels)} levels")
PY
mv "$apk" "$aab" "$out/"
cd "$out"
shasum -a 256 "$apk" "$aab"
