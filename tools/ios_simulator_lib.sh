#!/bin/bash
# Godot 4.7.1's official simulator library has only an Intel slice.
# Compile its Apple silicon equivalent locally, leaving ios.zip untouched.
set -euo pipefail
cd "$(dirname "$0")/.."
engine="$(python3 tools/godot.py)"
if [[ "$(uname -m)" != arm64 || "$("$engine" --version)" != 4.7.1.stable.* ]]; then
    echo "This helper targets Godot 4.7.1 on Apple silicon." >&2
    exit 1
fi

mkdir -p build/ios/toolchain
touch build/.gdignore
cd build/ios/toolchain
source_dir=godot-4.7.1-stable
archive="$source_dir.tar.xz"
if [[ ! -f "$archive" ]]; then
    curl --fail --location --retry 2 "https://github.com/godotengine/godot/releases/download/4.7.1-stable/$archive" -o "$archive.part"
    mv "$archive.part" "$archive"
fi
echo "0230d490846467c4fd772cc70b08dc56cb3adfedd55d039de0af74ddfdba00eb  $archive" | shasum -a 256 -c -
if [[ ! -f "$source_dir/SConstruct" ]]; then
    tar -xf "$archive"
fi
if [[ ! -x env/bin/scons ]]; then
    python3 -m venv env
    env/bin/python -m pip install scons==4.11.1
fi
cd "$source_dir"
../env/bin/scons -j"${JOBS:-8}" platform=ios target=template_release arch=arm64 simulator=yes \
    vulkan=no metal=no optimize=none debug_symbols=no
lib=bin/libgodot.ios.template_release.arm64.simulator.a
xcrun lipo -verify_arch arm64 "$lib"
cp "$lib" ../../libgodot-4.7.1-simulator.a
