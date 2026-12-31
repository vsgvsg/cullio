# Cullio

macOS app that groups similar shots in the Apple Photos library, suggests the best, compares them side by side
and deletes the rejected ones. SwiftUI, PhotoKit, Vision, Core Location; no third-party code. Needs macOS 26+.
See `README.md` for user-facing behavior, shortcuts, privacy and where data is stored. Keep it current.

## Commands

    scripts/test.sh          # tests (use this, not plain `swift test`)
    scripts/build-app.sh     # builds and signs build/Cullio.app
    open build/Cullio.app

Before rebuilding the bundle, check the app isn't open: `pgrep -f build/Cullio.app/Contents/MacOS`. If it is, ask
the user to quit it; don't kill it. To only compile: `swift build -c release --product Cullio --scratch-path .build/app`.
Tests and app use separate scratch paths, so they can run in parallel.

## Toolchain: Command Line Tools only, no Xcode

- `@State` and `#Preview` don't compile: their macro plugin ships with Xcode. Use the `@Observable` `LibraryModel`,
  or `@StateObject` for view-local state.
- `scripts/test.sh` passes the plugin path that the Testing macros need.
- SwiftPM stamps the deployment target as the SDK version, and macOS picks the app's look from it. Targeting below
  26 silently turns Liquid Glass off.
- Builds are signed with a self-signed certificate, "Cullio Local Signing", in the user's login keychain. It keeps
  Photos access across rebuilds; ad hoc builds lose it. Don't delete or recreate it. If access is lost anyway,
  `LibraryModel.start` asks again and restores the saved results.

## Layout

- `Sources/CullioCore`: logic without UI, covered by tests. `LibraryScanner` runs the pipeline:
  `PhotoSource` > `Grouper` > `Analyzer` (Vision, cached by `AnalysisCache`) > `Scorer` > `ShotGroup`.
  `DateSection` builds the year > month > day > place tree. `PlaceNamer` looks up place names.
  `Decisions` remembers the user's choices per photo and puts them back after every scan.
- `Sources/Cullio`: the app, with `LibraryModel` covered by `Tests/CullioTests` using a fake library. `LibraryModel` holds all state, `Session` saves it, `ReviewAction` defines the
  single-key shortcuts for both the menu and the key monitor.

## Rules for deletion

- Only approved groups are deleted from, and any change to a group's decisions revokes its approval.
- Approve All leaves out groups the user hasn't opened as they are now (`LibraryModel.opened`). Some groups mix different
  shots, and the suggested best is often not the user's.
- A group keeps at least one photo unless the user explicitly chose Reject All (`rejectAll`).
- `DeletionPlan` checks again right before deleting. If a group's keepers have vanished, or any of its photos changed
  since the scan, nothing in it is deleted.
- A photo the user kept is never suggested for deletion again. Every change to a group goes through
  `Decisions.remember`; suggestions the user didn't act on must not, or they would count as decisions.
- Favorites win and start out kept. Only Reject All or the user's own choice rejects them.
- Matching is cautious on purpose: missing a match is better than grouping different photos.

## Decisions

- Photos never leave the Mac. The app is sandboxed with no network entitlement; don't add one. Never allow PhotoKit
  network access (iCloud downloads).
- Place names are the one exception. PhotoKit on macOS has only coordinates, and the user chose Apple's online
  geocoder over a bundled city list. Send only `MapCell` centers (about 500 m), once per cell. `CLGeocoder` works
  without the network entitlement.
- `CLGeocoder` is deprecated, but MapKit's replacement has no neighborhood names except through deprecated API.
- Follow Apple's own apps, Mail in particular: the title shows the selection (date, then place and time), never the
  app name; sidebar rows use plain `Label` icons; actions are in the toolbar.
- The sidebar starts with every section collapsed, so `LibraryModel.expanded` isn't saved. Moving on after an approval
  opens it down to the next group and scrolls there.

## Gotchas

- A focused sidebar list takes letter, arrow and Return keys before menu shortcuts see them, hence the key monitor
  in `ReviewAction`.
- SwiftUI's slider is not an `NSSlider`, so the key monitor learns about its focus from `isSliderFocused`. It
  passes the arrow keys on itself, because menu shortcuts come before the focused view, except for a list.
- The same SDK stamp of 26 makes a toolbar `Menu` invisible to accessibility, whatever its modifiers. Whatever is in one
  must also be in the menu bar, as in View > Filter.
- `ContentView` must show results through a single branch. With one per phase, every scan rebuilds the window.
- `DateSection.ID` must not depend on the place name. If a selected row's section changes identity, the list leaves
  a stale highlight.
- Raise `AnalysisCache.File.currentVersion` whenever `Analyzer` measures something differently.
- New `Session` fields must be optional, or existing users' saved decisions fail to load.
- Vision returns made-up eyes, all points in one spot, for a face lower than about 8% of the image. Measure eyes on a crop
  around the face, as `Analyzer.eyeOpenness` does.
- Vision feature print distances don't separate shots cleanly. In a blind test on 433 real snapshots, pairs under 0.10 were
  almost always one shot, but at 0.15 to 0.25 a third were different ones. `Similarity.normal` is 0.18: had
  every group been approved unseen, 170 of 236 duplicates would have gone and 6 shots would have been lost entirely.
  At 0.25 it was 200 duplicates and 19 shots.
- The suggested best is only a suggestion: in the same test it was the user's own choice in 58 of 114 shots, against 45 by
  chance. `Scorer` weights fitted to those answers did no better on shots left out, so don't adjust them on small samples.

## Releases

The version is in `Support/Info.plist`; the tag is `v` plus the version. Builds contain debug info with source paths, and
so the user's name and folders. Plain `strings` doesn't show them. Remove it before zipping, then sign again:

    strip -S build/Cullio.app/Contents/MacOS/Cullio
    codesign --force --sign "Cullio Local Signing" --entitlements Support/Cullio.entitlements build/Cullio.app
    grep -ac "/Users/" build/Cullio.app/Contents/MacOS/Cullio    # must print 0
    ditto -c -k --norsrc --keepParent build/Cullio.app Cullio-<version>.zip

Releases are for Apple silicon only and aren't notarized, so the release text must explain System Settings >
Privacy & Security > Open Anyway. Create them as drafts; the user decides when to publish.

`docs/icon.png`, shown in the README, is a cropped, smaller copy of `Support/AppIcon.png`. Replace both together.

## Trying the UI without the Photos library

Never test against the user's real library. Use a folder of images, whose modification dates count as capture dates:

    CULLIO_FOLDER=/path/to/images .build/app/release/Cullio

It scans on launch, saves no session, and "deletes" into a `Deleted` subfolder, so use copies. Capture the window
with `screencapture -l <window id>`.

Test keys with the app in front. Keys sent straight to a background window skip the menu shortcuts, which hid that those
took the arrow keys from the slider.

## Verified by the user

- Deleting through PhotoKit: by 2026-12-31 the user had removed hundreds of photos from their real library with the app.

## Not verified yet

- Downloading a release and opening it on another Mac. The Open Anyway steps come from Apple's support page.
- Using the app with VoiceOver. Only what it exposes to accessibility was checked.
- How well the eye scoring finds closed eyes. The limits in `Analyzer.eyeOpenness` come from about 170 real faces, compared
  with Core Image's blink detector, not with labels made by hand. Only 12 of those were closed, and it missed about half.
- How PhotoKit deletes bursts. `PhotosLibrarySource.info` leaves out every photo with a `burstIdentifier` until that is
  known, both when scanning and when checking before deletion.
