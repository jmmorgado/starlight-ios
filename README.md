# Starlight

**Starlight** is a game streaming client for iPhone, iPad and Apple TV, built on [Moonlight for iOS](https://github.com/moonlight-stream/moonlight-ios). It streams games from a PC running Sunshine, Apollo, Vibepollo, Vibeshine or Rubylight, and wraps them in a console-style, native iOS 26 and tvOS 26 interface with Liquid Glass, game artwork and your Steam stats.

Streaming itself is Moonlight's: same video, audio, input and pairing. Starlight adds everything around it.

[![Latest release](https://img.shields.io/github/v/release/jmmorgado/starlight-ios?label=latest%20build)](https://github.com/jmmorgado/starlight-ios/releases/latest)

## Features

### Home, Library and Search
- **Home:** the featured game with full-screen artwork, **Play** (or **Resume** and **Quit** when it's already running), then **Continue Playing** and **Ready to Play** rows. Pinned games always come first.
- **Library:** your whole collection, meaning every Steam game you own plus everything on the PC, merged by Steam appid. Games on the PC carry a **Ready to Play** badge. Filter by All / Ready to Play / Not Installed and sort by Name, Recently Played or Most Played.
- **Search** across the whole collection.
- The horizontal game cards on Home have a **•••** with **Play** and the game page's options, like the Apple TV app's.
- Native iOS 26 tab bar, navigation bar and menus, with the system Liquid Glass animations. The PC button at the top right shows the PC's name with its status dot (online, offline, not paired), and turns into a green check when it connects. Text follows the system **Text Size**, and **Reduce Motion** stops the Home carousel from moving on by itself.

### iCloud
- Your Steam account and keys, pinned and hidden games, recently played and artwork choices follow your Apple ID to your other devices through iCloud (no server). PCs, pairing and stream, controller and audio settings stay on each device, so each device is its own client on the PC.
- On a new device the setup skips the Steam step; reinstalling on the same device brings Starlight back as it was, with no setup and no new PIN. The unsigned `.ipa` works the same, without syncing.

### Game page
- Opens with the native zoom transition.
- **Steam playtime:** total hours, last two weeks and last played date.
- **Achievements:** progress bar and the full list with icons, unlock dates and rarity. Rare ones (under 10% of players) are highlighted in gold, and hidden ones stay hidden until unlocked.
- **Controller support** from Steam (full, partial or keyboard only), also on the Home carousel and the cards.
- **Trailers** in the system full-screen player, with AirPlay.

### Artwork
For every game, installed or not, each image (cover, background, logo) comes from the first source that has it:
1. Your pick in **Edit Artwork**
2. Steam's official artwork, for games with a Steam appid
3. [SteamGridDB](https://www.steamgriddb.com): by Steam appid, or by name for games that aren't on Steam (emulated games, for example)

Icons skip Steam (its icons are too small). **Edit Artwork** works on every game: pick the right SteamGridDB game or a specific background, cover and logo. Your choices survive re-downloads. Steam artwork needs no key; SteamGridDB needs a free API key. Images from the web are kept on the device (up to 300 MB), so they show at once, also offline.

### Straight into a game
- **Pin** up to 4 games to the app icon's long-press menu. They launch straight into the stream with a loading screen showing the game's art.
- **Start Game** action for Shortcuts, Siri and Spotlight, with the game list read from the PC.
- `starlight://launch?host=<PC>&app=<game>` deep links. **Copy Shortcut Link** builds them for you.
- **Save Icon to Photos** to give a home screen shortcut the game's icon.
- **Wake-on-LAN:** pinned games, links and Shortcuts wake the PC automatically when it's off and wait for it to come online. **Wake PC** is also in the PC menu.

### Controller
- Full controller navigation of the interface: D-pad / left stick to move, **A / ✕** opens a game page, **R2** plays, **Options** opens the game menu, **L1 / R1** switch tabs, **Y / △** search, **X / □** PC.
- In the stream, iOS 26 reserves the Home button for Apple's Games app: **hold Start** for a second to open the stream menu (a short press still reaches the game), and tap **Start + Select** (Options + Share, Menu + View) to send **Guide** to the PC.
- **On-screen gamepad:** **Controller Layout** (Xbox, DualSense or Nintendo Switch) follows the last controller you connected, or your own choice, whichever came last. **On-Screen Gamepad** turns off when a controller, keyboard or mouse connects and back on as soon as they're all disconnected; switch it yourself any time, in Settings › Controls or the stream menu. On iPhone it keeps clear of the Dynamic Island or notch, moving in only as much as needed.

### Stream menu
- A small clear-glass **•••** button shows at the top centre for a few seconds when the stream starts (always, with **Always Show Menu Button**), in the same place with or without the on-screen gamepad. Pull it (or swipe from the left edge) and it stretches; past a short distance it morphs into the menu panel, and back into the button when you close it. Holding Start opens it too.
- **Statistics** show as a small glass capsule at the top centre (latency, frame rate, lost frames, resolution, codec); tap its ✕ to hide it.
- The panel: back to game, keyboard (the iOS keyboard, also with a 3-finger tap), Controls, Stream Settings (Video and Audio, applied with Apply and Reconnect), stats, disconnect and quit. It's as tall as its options, and the game keeps playing behind it, undimmed.
- **Quick Suspend** (Rubylight): the button shows only when the game can be suspended; when it can't, a short card says why.
- **External Display:** with the game on the TV as a second screen, the on-screen gamepad and the keyboard show on your iPhone or iPad over the game's artwork. Mirror shows everything on both screens.

### Apple TV
- **Home** with the featured game and its trailer (press up to watch it in full screen), then Continue Playing, Pinned and Ready to Play rows. **Library**, **Search** and **Settings** in the sidebar, with the profile's name at the top (runs as the current Apple TV user).
- **Game pages** that open with a zoom from the card, the neighbouring games to the sides, and Patches, News and Achievements rows.
- **App icon and Top Shelf image** with the Starlight name next to the logo, and room around it for the focus effect.
- **Top Shelf:** your pinned games, then the ones on the Home carousel, with their Steam or SteamGridDB picture; Play starts the game and selecting one opens its page.
- **Stream menu** laid out like the Apple TV's Settings: the game's name at the top, the options on the right with the game visible behind, values changed with left and right, Stream Settings and Controls on their own pages, Quit Game's confirmation as a page. Statistics show in a glass capsule at the top of the screen.
- **Rubylight:** launch curtain (with Show PC Screen), guests and Quick Suspend, as on iPhone.
- **Setup guide** on the first launch (and from Settings › About): the software for your PC with a QR code to its download page, finding and pairing your PC (with a QR code that opens the PC's pairing page on your phone), Steam, and your Siri Remote and game controllers.
- **Carousel** moved with left and right, one game per press, sliding like the game page's cards. With no PC chosen, the Home lists the PCs on your network, with Add PC by Address….

### Stream settings
- For all PCs, or each PC with its own.
- **Bitrate** from 5 to 300 Mbps, with the **recommended** one worked out as Moonlight does from the resolution and frame rate.
- **Video Codec**, **120 FPS** and **HDR** show greyed out when your iPhone or iPad can't use them.
- **Wake PC Automatically** (Settings › Connection) wakes the PC as soon as you open Starlight or a game page, and when a shortcut or link starts a game.
- Settings are in the same order on iPhone, iPad and Apple TV: This PC, Controller (with one connected), PCs, Streaming (Stream Settings and Controls), Connection, While Streaming, Library and About.
- **Audio:** Stereo, 5.1 Surround or 7.1 Surround (surround needs an output with that many channels, like a TV or receiver over HDMI), and Play Audio on PC.

## Requirements
- iPhone or iPad on **iOS 17** or later; **iOS 26** for the full Liquid Glass design (iOS 17 and 18 fall back to materials).
- Apple TV 4K on **tvOS 17** or later (the Top Shelf needs tvOS 18).
- A PC running **Sunshine**, **Apollo**, **Vibepollo**, **Vibeshine** or **Rubylight** (Rubylight adds the launch curtain, guests and Quick Suspend).
- Optional: a SteamGridDB API key for artwork, and a Steam Web API key for playtime, achievements and the full library.

## Install

### TestFlight
Starlight goes to **TestFlight**, signed by Apple: each release with the same version number, and every development build in between as the next version (Settings › About shows "Build N"). Installed from TestFlight, the app lasts 90 days and updates on its own; testers are invited from App Store Connect. Each release also fills in the App Store page, ready to send for review. On the App Store, Starlight is a paid app with every feature included: no in-app purchases, subscriptions or ads. The same app installs on **Apple TV** from TestFlight, with Starlight's own Apple TV interface (one app on the App Store for iPhone, iPad and Apple TV). The App Store page (texts and screenshots) lives in [`appstore/`](appstore/), and Starlight collects no data: see the [privacy policy](PRIVACY.md).

### Sideloading
Each push to the `starlight` branch also builds an unsigned `.ipa` with GitHub Actions and publishes it as a [release](https://github.com/jmmorgado/starlight-ios/releases).

1. Download `Starlight.ipa` from the [latest release](https://github.com/jmmorgado/starlight-ios/releases/latest).
2. Install it with [Sideloadly](https://sideloadly.io) (Windows or macOS) using your Apple ID. Starlight has its own Bundle ID (`com.jmmorgado.starlight`), so it installs alongside the official Moonlight.
3. On the iPhone, trust your Apple ID in **Settings › General › VPN & Device Management** and enable **Developer Mode** if asked.

With a free Apple ID the app expires after 7 days. Reinstall the same `.ipa` over it (your data stays) or use Sideloadly's auto refresh. To update, install a newer `.ipa` with the same Bundle ID.

## Setup
On first launch, a **setup guide** walks through all of this (PC software, finding and pairing the PC, the games list, Steam, getting around with a controller and the shortcuts in a stream). It works in portrait and landscape on iPhone and iPad, and opens again from **Settings › About › Setup Guide**. New installs start with the stream filling the screen at 60 FPS and 50 Mbps and, with a TV connected, on the TV as a second screen at the TV's resolution (the guide's last step shows this). **Settings › Reset Starlight** erases this device only, or this device and what syncs through iCloud, and closes the app.

1. **Pair your PC:** open Starlight, pick the PC and enter the PIN in the Vibepollo / Sunshine web UI.
2. **Let Starlight see your games:** in the Vibepollo web UI, go to **Client Management**, open this iPhone and enable **List applications**, **View streams**, **Launch applications**, **Controller input** and **Touch input**. Without them, Starlight can't show your games, start them or send your input.
3. **Artwork (optional):** Steam games get Steam's artwork without any setup. For games that aren't on Steam, missing images and Edit Artwork, sign in on steamgriddb.com, generate a key under **Preferences › API** and paste it in **Settings › Game Artwork**.
4. **Steam:** create a key at [steamcommunity.com/dev/apikey](https://steamcommunity.com/dev/apikey) and paste it in **Settings › Steam** with your SteamID64 or profile URL. Your profile's **Game details** must be public for playtime and achievements.

Both API keys are stored in the Keychain, synced through iCloud Keychain to your other devices.

A step-by-step guide to pinning, Shortcuts, links and fixing artwork is in [SHORTCUTS.md](SHORTCUTS.md).

## Building

### Without a Mac (GitHub Actions)
[`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml) builds the app with Xcode 26 (iOS 17 minimum) on a macOS 26 runner on every push to `starlight` (or manually from **Actions › Build unsigned IPA › Run workflow**) and publishes a release:
- Tag `v0.<N>.0` and title **Starlight build N**, where N is the workflow run number.
- Notes come from `.github/release-notes/build-<N>.md` when that file exists, or from the commit message otherwise.
- Commits with `[skip ci]` in the message don't build.
- Pushes to any other branch run [`build-test-ipa.yml`](.github/workflows/build-test-ipa.yml): same `.ipa`, kept as a workflow artifact for 14 days instead of a release.
- [`testflight.yml`](.github/workflows/testflight.yml) (pushes to `starlight` and `review-fixes`, one workflow so build numbers never repeat) signs the app and uploads it to App Store Connect with the App Store Connect API key in the `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8` secrets (Admin role). It signs with the fixed Apple Distribution certificate in the `DIST_CERT_P12` and `DIST_CERT_PASSWORD` secrets (made or renewed on Windows with [`tools/new-distribution-cert.ps1`](tools/new-distribution-cert.ps1)), or a temporary one when it's missing, with a designated requirement on the team ID.
- [`appstore-metadata.yml`](.github/workflows/appstore-metadata.yml) fills in the App Store page from `appstore/` (texts, What's New, screenshots, version and build). It runs by itself after each release's TestFlight upload, with that build, without submitting; by hand it updates the page again or, from `starlight` only, sends it for review.

### With Xcode
1. `git clone --recursive -b starlight https://github.com/jmmorgado/starlight-ios.git`
   (if you cloned without `--recursive`, run `git submodule update --init --recursive`)
2. Open `Moonlight.xcodeproj` and select the **Moonlight** target (it builds Starlight).
3. Under **Signing & Capabilities**, choose your team. With a free Apple ID you may need to change the **Bundle Identifier** to something unique.
4. Select your iPhone and run.

## Repository layout
| Path | What's there |
|---|---|
| `Limelight/Core/` | Starlight's features without interface, shared by iPhone, iPad and Apple TV: library, game menu, Steam, artwork, stream settings, iCloud (see its [README](Limelight/Core/README.md)) |
| `Limelight/Home/` | The iPhone and iPad interface: Home, Library, Search, game page, settings |
| `Limelight/TV/`, `Moonlight TV Top Shelf/` | The Apple TV interface and its Top Shelf extension |
| `Limelight/Intents/` | Start Game App Intent for Shortcuts, Siri and Spotlight |
| `Limelight/Stream/`, `Limelight/Input/`, `Limelight/ViewControllers/` | Moonlight streaming and input, plus the Starlight stream menu and controller shortcuts |
| `moonlight-common/` | Moonlight's streaming core (submodule) |
| `.github/release-notes/` | Hand-written release notes, one file per build |
| `tools/` | Maintenance scripts, such as release retagging |

## Roadmap
- Adapting to the iOS 27 and tvOS 27 SDK (Xcode 27)

## Credits and license
Starlight is a fork of [Moonlight for iOS/tvOS](https://github.com/moonlight-stream/moonlight-ios) by the Moonlight team, and is distributed under the same **GNU GPL v3** license. See [LICENSE.txt](LICENSE.txt). It is not affiliated with Moonlight, NVIDIA, Valve or SteamGridDB.
