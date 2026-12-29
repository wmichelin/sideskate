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

Check both landscape orientations and keep controls clear of the camera and home indicator.

- On a fresh profile, open **Tutorial** at the top of Home. Follow the left thumb cue to roll and brake, then the right thumb cues to ollie and flip. Confirm the cues clear when touched, the skater stays visible and completion hands off to wallrides. Return Home and check that Skate Parks is selected and Tutorial can be replayed.
- In **My Skater → Boards**, inspect a locked board, choose Koi Tide, rotate, zoom and save. Relaunch, then cancel a different look. Confirm the original selection at home and during a flip.
- In **Quick Lines**, drag on the left to change lanes and reverse while charging on the right. Lift the steering thumb to coast. Retry, steer in the air to spin, land a line, hold to retry, mix two different flips, try the early mint band after earning Pit Crew, check both Neon Split exits and pass the device for a six-turn Duel. Interrupt a turn and confirm it restarts with the same player. Verify the solo records are unchanged after the Duel.
- In **Skate Parks**, preview School Yard, try any of the three Trick Match calls and switch to Free Skate. Background the app while holding a trick and check Pause and Resume. Enter Tutorial twice to verify a fresh checklist and the previous park selection.
- Play **Daily Spot** offline, save and replay a best, then check the privacy summary in **Settings → Privacy & credits**. Use the isolated [rankings service](../tools/daily-ranks/README.md) for posting and removal tests. The production manifest declares Gameplay Content and User ID for App Functionality and Analytics. It also declares Product Interaction, Device ID (the random per-install identifier) and Coarse Location (a possible region inferred at the collector) for Analytics. These data are linked to pseudonymous IDs. Tracking is disabled. The game does not use IDFA, IDFV or GPS.
- Check the one-time stats question on fresh installs and updates with sharing off. Confirm **No thanks** sends no stats, skips the question on relaunch and preserves the selected camera. Existing sharers skip the question. Use a designated QA session to check opt-in, retry and withdrawal against the [event guide](../tools/gameanalytics/README.md). Stop sharing and relaunch. Confirm that the local ID is gone, settings and scores are unchanged and no further stats are sent.
- Verify the packaged manifest and review the separate [App Store privacy answers](https://developer.apple.com/app-store/app-privacy-details/) before public submission. The manifest does not publish those answers.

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

### Release from the command line

Use `tools/testflight.py` for this game's two-group release. It uses a local
Apple Distribution identity and the **slashFM TestFlight CLI** App Store
provisioning profile. The login Keychain must be unlocked and allow codesign
to use that identity. Xcode command-line tools and Python's `cryptography`
package are required. Safari and Xcode Organizer can stay closed.

The App Store Connect team key needs the App Manager role. Keep the key
outside the repository at `~/.appstoreconnect/private_keys/AuthKey_<keyID>.p8`
and the corresponding `keyID` and `issuerID` in
`~/.appstoreconnect/slashfm-testflight.json`. Keep both files owner-only.
The key has team-wide permissions. The script targets only the registered
iOS app, the two named groups and TestFlight Beta App Review.

Follow AGENTS.md for validation and Git publication. From the repository
root, set `sha` to the reviewed full commit on main, `build` to the next
unused positive integer and `notes` to the English What to Test text.
Check existing builds and processing uploads before choosing a number.
The status command is read-only. Deploy signs and uploads to Apple.

```sh
build=$(python3 tools/testflight.py next)
python3 tools/testflight.py deploy "$build" --sha "$sha" --notes "$notes"
```

For the [skating playtest](gameplay.md#skating-playtest), append
`--skate-preview` to either the local `tools/ios.py` command or
`tools/testflight.py deploy`. The app opens in High Pop and offers all four
settings in Pause. Playtest saves use a separate filename prefix on iOS.
For the [rear camera playtest](gameplay.md#rear-camera-playtest), use
`--rear-preview` instead. With rear view selected, the app opens in Turntable
Free Skate. Check the starting curb, a held landing on the mint bar and a
manual around the outer bank. Verify
that a short push starts a run. Carve across the park, let go and
ollie. Check that diagonal travel carries through landing. Center, then
steer in the air to spin. Swipe left for a regular Kickflip. Check that
holding down brakes and reverses once. Use Pause to switch views mid-run. Check the score and timer, then relaunch and verify the preference.
In this preview choose **Pause → Tutorial**. Miss an Ollie by holding
past the curb. Confirm the camera returns to the start, lifting the
old touch does nothing and a new charge works. Use **Spots** to try
a switch flip down four steps, both manuals on the pink pad and a
square hit on the low bar in Change grind. Test **Again**, **Next**
and **Spots → Rail School**. Relaunch and verify checkmarks persist.
Opening Tutorial from side view should leave the saved view intact.

The view choice uses its own file. Existing skater and park records stay
available. Omit both flags to build the regular game with the side view.

Deploy verifies HEAD and origin/main, builds a clean Git archive and keeps
its logs in `build/ios/archives/testflight-<build>-<short-sha>/`. It checks
the signed IPA against the archive, checks for an existing upload again,
then verifies remote main immediately before uploading. If main moved,
rebuild from the newly reviewed revision. Never reuse an ambiguous delivery.

For an accepted upload, resume with the same build number and notes. This
command does not upload. It checks processing, sets the notes, adds missing
groups, submits for beta review when necessary and verifies Apple's response.

```sh
python3 tools/testflight.py distribute "$build" --notes "$notes"
python3 tools/testflight.py status "$build"
```

If a different build is awaiting review, leave it in place and resume later.
Report pending review separately from active external testing. The command
does not change the roster or submit a public App Store release. Renew the
signing certificate and matching provisioning profile before they expire.

To test Keychain access after setup or renewal, sign a temporary copy of
an existing archive. This discards the test IPA and never uploads it.
If macOS requests approval, verify the prompt names codesign and the intended
Apple Distribution key before allowing access.

```sh
python3 tools/testflight.py check-signing "$release_directory"
```

### Legacy account-based signing and recovery

The older Xcode account flow is a fallback for signing failures. Use the
verified clean release archive and check Apple's upload history first.

#### When the command line cannot see the signing account

Xcode Organizer can still use an active Apple account when `xcodebuild` reports
`Failed to Use Accounts` or Xcode preferences show an empty account list. We
confirmed this on build 26. Check the team picker in the running Organizer
before asking anyone to sign in again. Keep Xcode open. The web session in App
Store Connect, the API key and the Xcode signing session have different access.

1. Check Build Uploads and the delivery log first. A successful delivery,
   processing build or completed upload means **resume distribution**. Never
   upload it again. Resolve an ambiguous result with Apple before retrying.
2. For a confirmed pre-upload failure, reuse the exact clean archive with
   `commit.txt` and `Upload.plist`. Verify its SHA against remote main before
   uploading. If main changed, build the new verified revision. In the local
   publish-to-testflight skill, run the helper's `organizer SHA BUILD` mode for
   the same revision. It opens a copy in the background and selects the app
   and build. It can finish the specific packaging failure described below.
3. In Organizer, use **Distribute App → Custom → App Store Connect → Upload**.
   Select the existing development team. An unsigned archive can have a blank
   team even while the correct account is available. Keep symbols enabled,
   disable automatic build-number management and leave internal-only unchecked
   for the normal two-group release. Choose automatic signing. If Organizer
   reaches the upload confirmation, verify the exact version, team and remote
   main again, then finish it there.
4. If **Copy failed** appears after cloud signing, check this attempt's
   `IDEDistributionPipeline.log`. Apple's rsync can launch an incompatible
   Homebrew peer, which rejects `--extended-attributes` while copying Symbols.
   Keep the sheet open until the signed files are recovered. Use only the
   `XcodeDistPipeline.*` path from that exact failed Symbols copy. The parent
   directory contains `Root/Payload` and `Symbols`. The normal CLI now uses
   the system PATH for both rsync processes.
5. If manual recovery is needed, run the commands below from the checkout.
   The first packages and verifies locally. The second checks the release
   commit against remote main and uses the existing API key with Apple's
   `altool` to upload the already signed app. Only run the second after
   confirming that Apple has no accepted delivery. Neither command needs a
   new signing identity. The local key configuration contains the key ID and
   issuer ID. Keep the private key in its existing App Store Connect location.

```sh
python3 tools/recover_testflight.py "$release_directory" "$pipeline_directory"
python3 tools/recover_testflight.py "$release_directory" "$pipeline_directory" --upload
```

The recovery command verifies the distribution signature, signing team, bundle
ID, version, build, executable UUID, game pack and symbols. Keep the delivery
UUID. Verify processing, What to Test, and access for SideSkate Internal and
SideSkate Beta separately. An API key can upload and assign internal testers
while receiving HTTP 403 for external assignment. Use the App Manager key with
`tools/testflight.py distribute` after recovery. If that key is unavailable,
use the authorized Safari session to add the existing external group and
submit Beta App Review. Keep the existing tester roster and public link unchanged.
