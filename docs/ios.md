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

Check both landscape orientations. Scenery should fill the display with controls clear of the camera and home indicator. Tap the rider to edit, drag to spin, pinch to zoom and cancel. Choose **Play** and preview **Sunset Run**. A fresh profile starts in Rail School. Verify braking, lane changes, an ollie and a swipe trick, then return to Play and skate Sunset Run.
The Simulator uses the Compatibility renderer with reduced 3D resolution, smaller
shadows and no MSAA to limit software rendering costs. These overrides only
apply to the simulator export. Check graphics performance and
multi-finger controls on a physical device before inviting testers.

## TestFlight

First verify the archive locally. This works without an Apple account and
produces an unsigned archive that cannot be installed or uploaded.

```sh
python3 tools/ios.py archive
```

For distribution, sign in to **Xcode → Settings → Apple Accounts** with an
active [Apple Developer Program](https://developer.apple.com/programs/enroll/)
team. Register the explicit bundle ID under that team, then create the matching
iOS app in [App Store Connect](https://appstoreconnect.apple.com/apps).
Use the registered identifier for every build of the same app.

The following command creates a fresh signed device archive and **uploads it to
Apple**. Set `TEAM_ID` to the team's ten-character ID. Choose an unused,
increasing build number and pass `--bundle-id` if you changed the identifier.
Xcode automatic signing can create signing assets on the selected team.

```sh
python3 tools/ios.py testflight --team "$TEAM_ID" --build 1
```

Each run keeps its archive and logs under `build/ios/archives/`. If the upload
times out, check [build status](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)
before retrying. After processing, complete any required export compliance
questions and add the build to the intended [TestFlight group](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/).
The script does not invite testers or submit an App Store release.
