# Native iOS release

Build on a Mac with Xcode, Python 3.11+, Godot 4.7.1 and its matching iOS export template.
Use Godot's **Editor → Manage Export Templates** to install the template if needed.
The preset targets iPhone and iPad in both landscape orientations, iOS 16 or later,
with Godot's default A12 performance requirement. The game uses its existing touch controls.

## Local build

```sh
python3 tools/ios.py device
```

This compiles an unsigned Release app for device build verification. Installing on a
physical device requires signing. To run from Xcode, open
`build/ios/project/SideSkate.xcodeproj`, select the SideSkate target, choose your
team under **Signing & Capabilities**, and select your connected device.

Each build replaces the generated project. Keep permanent settings in
`export/ios_prod.cfg` and pass `--bundle-id` and `--build` when overriding the
defaults. The default identifier is `com.wmichelin.sideskate`. The marketing
version is 1.0.0 and the build defaults to 1. Logs and package checks are in
`artifacts/checks/ios/`. The exporter restores your local Godot presets.

## Simulator on Apple silicon

Install an iOS runtime under Xcode settings or with
`xcodebuild -downloadPlatform iOS -architectureVariant arm64`.
Godot 4.7.1's simulator library on this Mac contains only x86_64 code.
Run the helper once to build the matching arm64 library. It downloads and checks
the official Godot source archive, then runs SCons in a local virtual environment.
All generated files stay under `build/ios/`. Device builds use the original template.

```sh
./tools/ios_simulator_lib.sh
python3 tools/ios.py simulator
xcrun simctl list devices available
```

Pick a simulator in Xcode or Device Hub and set `DEVICE` to its UUID.

```sh
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl install "$DEVICE" build/ios/DerivedData/Build/Products/Release-iphonesimulator/SideSkate.app
xcrun simctl launch "$DEVICE" com.wmichelin.sideskate
```

Check that **Sunset Run** loads, holding and releasing **Ollie** jumps, tapping
**Flip** on the way up triggers a kickflip, and **Pause** returns to the menu.
The Simulator uses the Compatibility renderer with reduced 3D resolution, smaller
shadows and no MSAA to limit software rendering costs. These overrides only
apply to the simulator export. Check graphics performance and
multi-finger controls on a physical device before inviting testers.
