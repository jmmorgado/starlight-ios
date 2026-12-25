# Core

Starlight's features, apart from any interface. Everything here builds for **iOS / iPadOS and tvOS**
(both targets compile it) and is meant to stay that way for any platform added later (macOS, visionOS):
no app screens (a few small shared views: the trailer's video layer, Rubylight's curtain), nothing that only
exists on one platform without a check.

| Folder | What's there |
|---|---|
| `Library/` | `StarlightBridge` (the one bridge to Moonlight, `StarlightHomeController`; each platform supplies its screens through `StarlightPlatform.makeScreens`); `HostItem`, `GameItem` and `LibraryStore` (the PCs, the games, the rows of Home and the carousel, the actions sent to the streaming layer); `GameActions` (the game menu as data: which options, in what order); `DeepLink` (starlight:// links, read and written); `GameExports` (which games Spotlight, the Top Shelf and future widgets show) |
| `Steam/` | Steam account, owned and recent games, achievements (and their display order), store pages, news; `GameCollection` (Library entries, filters, sorting and search); `Trailers` (Autoplay Trailers setting and Wi-Fi rule, the main trailer, the carousel clock, the game info line); `TrailerPlayer` (a trailer and its video layer; `AppActivity`, the app in front) |
| `Artwork/` | `ImageStore` (memory and disk cache), artwork files, on-demand artwork for Steam games not on the PC; `ArtworkRequests` (the Edit Artwork screen's SteamGridDB requests) |
| `Stream/` | `StreamOptions` (what this device can choose), `StreamSettings` (the stream and controller settings as one value, read and written the same way by Settings and the stream menu), server extras and controller features; `StreamMenu` (the stream menu's items and when each shows); `StreamRules` (the same rules for Moonlight's Objective-C settings, used on Apple TV); `RubylightSession` (Rubylight during a stream: launch curtain, launcher notice, guests, Quick Suspend; the stream screen only hosts it through `RubylightHost`); `StreamGuests` (the guest list, read the same way by every stream menu) |
| `Settings/` | `StreamSettings.json`: the stream and controller settings for every device (options, names, values, sections, order, which reconnect, which need a touch screen); `SettingsSchema` reads it. Settings and the stream menu on iPhone, iPad and Apple TV are drawn from it, and `tools/gen_tv_settings.py` builds the Apple TV's Settings app page from it (CI checks they match). Change an option there, then run the script. `HostStreamSettings`: a PC's own stream settings. |
| `Sync/` | iCloud: what follows the Apple ID between devices, Apple TV included, the Steam and SteamGridDB keys too (`StarlightCloud`, `SyncedKeychain`) |
| `Pro/` | Starlight Pro (`ProStore`): the one-time purchase (StoreKit), whether it's on (`ProStore.isPro`), what it includes (`ProFeature`) and trying the free version. The features check it here in Core, so a locked feature is locked on every platform |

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
- New files here are added to **every** app target: `python3 tools/core_files.py add Limelight/Core/<Folder>/<File>.swift`
  (CI runs `tools/core_files.py --check`). A new platform's app target goes in that script's `APP_TARGETS`.
- System surfaces (search, Top Shelf, widgets, Siri) take their games from `GameExports` and their links from `DeepLink`.
- App extensions (the Apple TV's Top Shelf) get their own bundle ID and profile from the TestFlight workflow:
  add the suffix to `EXTRA_BUNDLE_SUFFIXES`; anything in `PlugIns/` is signed before the app.
- Things meant to follow the user to their other devices (catalog, artwork, settings) go through `Sync/`.
