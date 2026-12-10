# Core

Starlight's features, apart from any interface. Everything here builds for **iOS / iPadOS and tvOS**
(both targets compile it) and is meant to stay that way for any platform added later (macOS, visionOS):
no SwiftUI views, no UIKit screens, nothing that only exists on one platform without a check.

| Folder | What's there |
|---|---|
| `Library/` | `StarlightBridge` (the one bridge to Moonlight, `StarlightHomeController`; each platform supplies its screens through `StarlightPlatform.makeScreens`); `HostItem`, `GameItem` and `LibraryStore` (the PCs, the games, the rows of Home and the carousel, the actions sent to the streaming layer); `GameActions` (the game menu as data: which options, in what order) |
| `Steam/` | Steam account, owned and recent games, achievements, store pages, news; `GameCollection` (Library entries, filters, sorting and search); `Trailers` (Autoplay Trailers setting and Wi-Fi rule, the main trailer, the carousel clock, the game info line) |
| `Artwork/` | `ImageStore` (memory and disk cache), artwork files, on-demand artwork for Steam games not on the PC |
| `Stream/` | `StreamOptions` (what this device can choose), `StreamSettings` (the stream and controller settings as one value, read and written the same way by Settings and the stream menu), server extras and controller features; `StreamMenu` (the stream menu's items and when each shows); `StreamRules` (the same rules for Moonlight's Objective-C settings, used on Apple TV) |
| `Settings/` | `StreamSettings.json`: the stream and controller settings for every device (options, names, values, sections, order, which reconnect, which need a touch screen); `SettingsSchema` reads it. Settings and the stream menu on iPhone, iPad and Apple TV are drawn from it, and `tools/gen_tv_settings.py` builds the Apple TV's Settings app page from it (CI checks they match). Change an option there, then run the script. |
| `Sync/` | iCloud: what follows the Apple ID between devices, Apple TV included, the Steam and SteamGridDB keys too (`StarlightCloud`, `SyncedKeychain`) |

## How the layers fit

```
Moonlight (streaming, pairing, app lists)        Limelight/, moonlight-common
        │  dictionaries, closures
        ▼
Core (this folder): LibraryStore, Steam, artwork, settings, sync
        │  observed by
        ▼
Interface, one per platform:
  Limelight/Home/   iPhone and iPad (PhoneScreens; HomeModel keeps the navigation state)
  Limelight/TV/     Apple TV (TVScreens; TVModel keeps the navigation state)
```

Rules for new work:

- A feature's data, rules and actions go in Core; its screens go in the platform's folder.
- A platform difference inside Core is an explicit check (`#if os(tvOS)`) or a capability (see `GameAction.Capabilities`).
- New files here are added to **both** the Moonlight and Moonlight TV targets.
- Things meant to follow the user to their other devices (catalog, artwork, settings) go through `Sync/`.
