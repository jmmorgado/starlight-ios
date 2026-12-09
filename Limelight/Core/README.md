# Core

Starlight's features, apart from any interface. Everything here builds for **iOS / iPadOS and tvOS**
(both targets compile it) and is meant to stay that way for any platform added later (macOS, visionOS):
no SwiftUI views, no UIKit screens, nothing that only exists on one platform without a check.

| Folder | What's there |
|---|---|
| `Library/` | `HostItem`, `GameItem` and `LibraryStore` (the PCs, the games, the rows of Home, the actions sent to the streaming layer); `GameActions` (the game menu as data: which options, in what order) |
| `Steam/` | Steam account, owned and recent games, achievements, store pages, news; `GameCollection` (Library entries, filters and sorting) |
| `Artwork/` | `ImageStore` (memory and disk cache), artwork files, on-demand artwork for Steam games not on the PC |
| `Stream/` | `StreamOptions` (what this device can choose), `StreamSettings` (the stream and controller settings as one value, read and written the same way by Settings and the stream menu), server extras and controller features |
| `Sync/` | iCloud: what follows the Apple ID between devices (`StarlightCloud`, `SyncedKeychain`) |

## How the layers fit

```
Moonlight (streaming, pairing, app lists)        Limelight/, moonlight-common
        │  dictionaries, closures
        ▼
Core (this folder): LibraryStore, Steam, artwork, settings, sync
        │  observed by
        ▼
Interface, one per platform:
  Limelight/Home/   iPhone and iPad (HomeModel keeps the navigation state)
  (Apple TV)        to come, on the same Core
```

Rules for new work:

- A feature's data, rules and actions go in Core; its screens go in the platform's folder.
- A platform difference inside Core is an explicit check (`#if os(tvOS)`) or a capability (see `GameAction.Capabilities`).
- New files here are added to **both** the Moonlight and Moonlight TV targets.
- Things meant to follow the user to their other devices (catalog, artwork, settings) go through `Sync/`.
