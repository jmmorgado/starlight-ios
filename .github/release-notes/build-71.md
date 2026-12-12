Starlight's own interface on Apple TV.

## Apple TV

- **The sidebar**, as in the Apple TV app: your profile's name, Search, Home, Library, your PCs and Settings. Collapsed, it leaves the whole screen to the games.
- **Home**: a full-screen carousel of the games you played last, its trailer starting by itself with sound, the page dots just above the first row of cards, which shows over the picture. Then the same rows as on iPhone and iPad: Playing Now, Pinned, New on Your PC and Ready to Play.
- **Game cards** with the Apple TV's focus effect. Press and hold for the same game menu as on iPhone and iPad.
- **Game page**: Play, the game menu, trailers and screenshots, and what Steam says about the game.
- **Library** with the same filters and sorting as on iPhone and iPad, and **Search** across your PC's games and your Steam games.
- **PCs** in the sidebar: use, wake, refresh or pair each one, with the PIN on screen.
- Your Steam account, pinned games and artwork choices come from iCloud. Stream settings stay on the Apple TV.
- Starlight on Apple TV needs tvOS 18 or later.
- **Settings** open Starlight in the Apple TV's Settings app, like other Apple TV apps: stream and controller options, trailers, download artwork again, reset, and the version. Add PC is under PCs in the sidebar.
- **Home**: the carousel buttons look like the Apple TV app's (dark glass, white when selected), the page dots are centred, and the carousel moves up above the first row when you go down to it (and comes back when you go up).
- **Game page**: opens over the screen as a card, like the Apple TV app; move left and right to the games beside it. Play, the game menu and the trailer are back in view.
- **Stream settings on Apple TV** follow the same rules as on iPhone and iPad: 120 FPS and AV1 are offered, and a choice this Apple TV can't use (a codec it can't decode, a frame rate its screen can't show, HDR without an HDR screen) is replaced with one it can.
- Under the hood: the bridge to the streaming layer, the trailer rules, the carousel timing and the stream menu items are now shared by iPhone, iPad and Apple TV.
- **Stream menu on Apple TV**: Back or Play/Pause on the Siri Remote (or holding Start on a controller) opens a glass menu over the game, like the video player's: Back to Game, Keyboard, Stream Settings, Controls, Statistics, Stop Streaming and Quit Game. Changes that need it reconnect the stream, as on iPhone. Leaving the stream is now done from the menu (Play/Pause and a double Back no longer end it).
- **The same settings everywhere**: Settings and the stream menu on iPhone, iPad and Apple TV, and Settings › Starlight on Apple TV, now have the same options, names, groups and order (Video, Audio, Host, Controls). Each device keeps its own values; options that need a touch screen only show on iPhone and iPad.
- **Apple TV, closer to the Apple TV app**: smaller text on Home and game pages; the system's own buttons; the game page's trailer starts by itself, with sound (no trailer button). From Home the page opens as cards you move through left and right; going down expands it to the full page, and Back shrinks it again. From the Library or Search it opens straight as the full page.
- **Apple TV Settings** are in the app again, as on iPhone: PCs, Streaming (Stream Settings and Controls open in the Apple TV's Settings app), Library (Steam, Game Artwork, Autoplay Trailers, Hidden Games, iCloud), About and Reset.
- **PCs on Apple TV**: choosing one in the sidebar shows its options (Pair or Use This PC, Refresh Games, Wake PC, Test Network, Remove PC) instead of a page.
- **Game page on Apple TV, step by step like the Apple TV app**: it opens as a card with nothing selected; left and right move between games, up plays the trailer full screen, down selects Play as the card grows into the full page. Back goes to the top, then back to the card, then out.
- **Library on Apple TV**: portrait covers, and Show and Sort as the system's menu buttons.
- **Settings on Apple TV** look like the Apple TV's Settings app and have the same options as on iPhone and iPad, Stream Settings and Controls included (each device keeps its own values), plus Steam and SteamGridDB set-up for an Apple TV on its own.
- **Carousel**: the current dot fills as the trailer plays, on iPhone, iPad and Apple TV. On iPad, the logo and text stay over the trailer and Play is as wide as its title, like the Apple TV app on iPad.
- **iPad**: the status bar (time, network, battery) shows on Starlight's screens in both orientations; streaming still hides it.
- **Game page on Apple TV grows in place**: up reveals the whole trailer as the card fills the screen, down grows the card around its text into the full page; Back shrinks it back smoothly. The cards' pictures move a little slower than the cards as you move between games.
- **Apple TV Home**: logos in the middle of the cards; going down from the carousel shows the whole first row.
- **Steam and SteamGridDB keys reach the Apple TV through iCloud**: set them up once on iPhone or iPad and the Apple TV gets them, with your full Steam collection in the Library. Removing a key removes it everywhere.
- **Apple TV profiles**: Starlight runs as the current Apple TV user, each with their own PCs, settings and iCloud (switch users in Control Center by holding the TV button). The sidebar shows the profile's name at the top.
- **Smoother Apple TV transitions**: moving between games on the game page and from the carousel down to the rows is slower and the same everywhere, and the pictures' parallax is stronger.
- **Trailer full screen on Apple TV**: press up on the game page's card (Siri Remote or controller) to watch the trailer full screen; a hint at the top of the card says so. Up on the Home carousel does the same, without restarting the trailer. Only while a trailer plays (not on a still picture). Back or down leaves the full screen, back to the card or the carousel, with the video staying where it is. On the game page the text fades and the games beside it slide out to their sides as the trailer grows, and back in as it shrinks; the carousel shows the same "Press up" hint while its trailer plays.
- **Rubylight on Apple TV**: the launch curtain (the game's art until it's in front, with Show PC Screen when the PC needs you), launcher notices, Guests (let in, deny, change what they can do, kick, block) and Quick Suspend in the stream menu, with Quick Suspend in Settings › Connection. Only with a Rubylight PC that offers them.
- **Top Shelf on Apple TV**: with Starlight in the top row of the Home Screen, your Continue Playing and Pinned games show above it. Play on the remote starts a game; selecting one opens its page.
- **Patches, News and Achievements on the Apple TV game page**, as on iPhone and iPad: open any patch or news item to read it full screen.
- **Opening a game from a Home row on Apple TV**: the Home zooms in until the chosen card fills the place of the game's card, then fades into the game's cards (with the games beside it); Back goes the same way in reverse, with the game you ended on selected in the row. The carousel's ⓘ opens the game's full page on its own.
- **Apple TV sidebar**: Settings comes right after Library. Buttons and values on Settings and Library are white, without the gold.

### Fixed
- iCloud showed "Sign in to iCloud" on Apple TV while signed in, so nothing synced to it.
- Trailers didn't start on Apple TV (the app was never seen as active).
- Trailers didn't start on the Home carousel.
- Apple TV game page: opening a game from a Home row no longer slides on to the next game; the card no longer dips when you move between games; the Home no longer shows through the cards.
- Apple TV: Steam games that aren't on your PC showed only their names in the Library, on Home and on the game page; they now show Steam's artwork, as on iPhone. Steam data also loads by itself on launch (no Refresh needed).
- Apple TV game page: leaving the trailer full screen after moving to another game went back to the first game.
- Apple TV Home: leaving the carousel's full-screen trailer scrolled down to the first row instead of staying on the carousel.
- Apple TV game page: in the trailer full screen, down didn't leave it and Back closed the page (with the trailer still playing).
- Apple TV game page: moving between games sometimes left the game in front dimmed; the trailer no longer shifts as it grows to full screen (it stays in place and the rest of the picture shows around it); the full page opens with Play selected (also from a card with the games beside it); the trailer always plays on the game in front, never on the one beside it; no flicker as the trailer grows to full screen.
- Apple TV Home: the carousel's Next arrow shows the white circle only when selected, and the "Press up" hint no longer moves the trailer.
- Apple TV stream menu: Quit Game and Cancel showed to the left of the game's name.
- Apple TV: the Running badge on game cards is a smaller, translucent grey glass instead of green.
- Apple TV: the Top Shelf shows your pinned games, then the games on the Home carousel, with no game twice. Settings › About shows how many games Starlight shared and whether the Top Shelf read them.

### Changed
- Wake PC Automatically now also covers what Connect Early did (waking the PC as soon as you open Starlight or a game page): one setting instead of two, the same on iPhone, iPad and Apple TV.
- Apple TV statistics: the same glass capsule as on iPhone and iPad, at the top centre (latency, frame rate, network drops, resolution and codec), instead of Moonlight's four lines of text.

- Settings are in the same order on iPhone, iPad and Apple TV: This PC, Controller (only with one connected), PCs, Streaming, Connection, While Streaming, Library and About. The Apple TV gains This PC and Controller; Quick Suspend moved to While Streaming. Stream Settings and Controls are separate pages everywhere: in Settings on iPhone, iPad and Apple TV, and in the stream menu.
- Apple TV stream menu: laid out like the Apple TV's Settings app. The game's name at the top with what the focused option does under it, the options on the right and the game visible on the left. Settings change in place with left and right on the remote. The rows are the system's own, on a solid dark background so they read over bright pictures; Quit Game opens its confirmation as a page, like the other options; the focused row is no longer cut at the sides or outlined, here and in Settings. Controls shows its arrow like Stream Settings. No background, only a soft blur while the game is suspended with Quick Suspend.
- Apple TV statistics sit closer to the top of the screen; the Rubylight notice goes under them.
- Apple TV Top Shelf: your games now appear above Starlight on the Home Screen, with their Steam picture or, for games outside Steam, their SteamGridDB picture. The extension was built with the old extension type, which tvOS 26 stops before it runs.

- Quick Suspend: while the game is suspended, pressing Suspended in the stream menu resumes it and the menu stays open, on iPhone, iPad and Apple TV. It's greyed only when the game can't be suspended.

- Apple TV launch curtain: Show PC Screen is a native capsule button, the same SwiftUI button as Play on a game page, round from the moment it appears.

- Apple TV stream menu: left and right on the remote change Resolution, Frame Rate, Bitrate and the other settings with arrows. Show and Hide Statistics no longer close the menu.

### Under the hood
- Rubylight's launch curtain, launcher notice, guests and Quick Suspend now live in one shared module for every device (no change to how they look or work).
