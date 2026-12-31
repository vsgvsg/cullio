# <img src="docs/icon.png" width="48" height="48" align="absmiddle" alt=""> Cullio

**Your photos never leave your Mac.** Cullio is a private macOS app that finds similar shots in your Apple Photos
library, suggests the best one, shows them side by side, and deletes the ones you reject.

All the analysis runs on your Mac. There are no uploads, no account and no tracking, and the app has no network
permission, so macOS blocks it from making connections itself. Only place names are looked up online: Apple's geocoder gets
coordinates rounded to about 500 m, never a photo. See [Privacy](#privacy) for the details.

It uses only Apple frameworks (SwiftUI, PhotoKit, Vision, Core Location) and runs on macOS 26 or later.

![Cullio comparing two shots of the same church, with the suggested best on the left](docs/screenshot.webp)

## Build and run

    scripts/build-app.sh
    open build/Cullio.app

This needs only the Xcode Command Line Tools. `scripts/test.sh` runs the tests.

macOS asks for Photos access on the first scan. After that, Cullio scans by itself at launch.

macOS remembers that permission across rebuilds only if they are signed with the same certificate. The build script
uses one named "Cullio Local Signing" from your keychain if it exists, or the one named in `CODESIGN_IDENTITY`.
Without either it signs ad hoc, and macOS asks again after each change.

To try it without your Photos library, point it at a folder of images. "Deleting" then moves files into a
`Deleted` subfolder. The sandbox blocks folder access, so run the unbundled binary:

    CULLIO_FOLDER=~/some/folder .build/app/release/Cullio

## How it works

1. **Group.** Shots taken close together (1 minute by default, up to 15 with the sidebar slider) are compared with Vision feature prints. A shot
   joins a group only if it resembles every photo already in it.
2. **Score.** Within a group: sharpness, Vision's aesthetics score, face capture quality, open eyes and
   resolution. The weights are in `Scorer.swift`. Favorites always win and are kept.
3. **Review.** Select a year, month, day or place to see its groups. In a group, Return approves it, left and right arrows change the shot on the right, K keeps or rejects it,
   B makes it the best, X rejects the whole group, and Z zooms both photos.
   Approving moves on to the next group, and the sidebar opens down to it. At launch only the years are showing.
   Review > Approve All Opened Groups approves every group you have looked at, and says how many it skipped.
4. **Delete.** Only approved groups are touched, and each keeps at least one photo unless you reject the whole group. macOS asks for
   confirmation, and photos go to Recently Deleted. With iCloud Photos on, they are deleted on all your devices.
   A group is skipped if its photos were changed in Photos after the scan, for example made a favorite.

Cullio remembers what you decided for each photo. Photos you kept stay kept in later scans, and decisions come back
when you change the filters and return. If a photo was changed in Photos, its group keeps your choices but needs
approval again.

## Privacy

Photos never leave your Mac. The app is sandboxed without the network entitlement, so macOS blocks it from making
connections itself. It never asks Photos to download originals; photos that are only in iCloud are judged by their
local thumbnail.

One thing does go online: place names in the sidebar. PhotoKit only provides coordinates, so Cullio asks Apple's
geocoder (`CLGeocoder`), which macOS contacts on its behalf. It sends coordinates rounded to about 500 m, once per
area, at no more than about 50 a minute. Offline, the sidebar shows coordinates instead.

## Where data is stored

Everything is in the app's sandbox container, `~/Library/Containers/local.cullio.app/Data/Library`:

- `Application Support/Cullio/session.plist`: settings, the last results, your decisions and which groups you opened. If it can't
  be read, it is renamed to `session-unreadable-<time>.plist` and Cullio starts over.
- `Caches/Cullio/analysis.plist`: measurements for each photo
- `Caches/Cullio/places.json`: place names

At launch Cullio shows the last session and checks the library for changes. Quit it and delete these files to start
over; your photos are not affected.

## Limits

- Bursts and videos are ignored.
- Screenshots and documents are skipped unless you include them in the filter menu, in the toolbar or under View.
- Look at every group before you approve it. In a test on one person's photos, the suggested best was their own choice
  in about half of the shots, and about one group in eight mixed different shots.
- Eye detection is a rough estimate from face landmarks, so check portraits yourself.

## License

[MIT](LICENSE)
