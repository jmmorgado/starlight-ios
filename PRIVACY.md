# Starlight privacy policy

*Last updated: 29 December 2026*

Starlight doesn't collect, store or share any personal data. There are no accounts, no analytics, no advertising and no tracking. Starlight's developer receives nothing from the app.

## What stays on your device
Your PCs and their pairing certificates, your stream, controller and audio settings, and cached artwork stay on your iPhone, iPad or Apple TV.

Starlight also keeps a copy of this device's identity and paired PCs in the Keychain, on this device only, so reinstalling Starlight brings it back as it was, without a new PIN.

## What syncs through iCloud
If you're signed in to iCloud, Starlight keeps a few library choices in your own iCloud, so they're the same on every device with your Apple ID:
- your Steam account (SteamID), pinned and hidden games, when each game was last played, and the artwork you picked in Edit Artwork, in iCloud's key-value storage;
- your Steam Web API and SteamGridDB keys, in iCloud Keychain.

This data is stored by Apple in your iCloud account, under Apple's privacy policy. Starlight's developer can't see it. Without iCloud, everything works on the device alone.

## Erasing your data
- **Settings › Reset Starlight › Reset This Device** erases what Starlight keeps on this device, including the Keychain copy. What syncs through iCloud isn't touched and comes back when Starlight opens again.
- **Settings › Reset Starlight › Reset This Device and iCloud** also erases what syncs through iCloud, including the keys in iCloud Keychain, on all your devices.
- Deleting the app removes its data from the device, except the Keychain copy (the system keeps Keychain items after an app is deleted) and what's in iCloud. Use Reset Starlight before deleting the app to remove the Keychain copy.
- To stop syncing, turn off iCloud for Starlight in the Settings app. The Steam and SteamGridDB keys follow iCloud Keychain.

## Who Starlight talks to
- **Your PC**, over your local network (or a network you connect it to), to find it, pair, list its games and stream.
- **Steam** (Valve): artwork, store details, trailers and news for the Steam games Starlight shows are requested from Steam's servers by the game's Steam ID, without any account. Only if you add your Steam account, your games, playtime and achievements are also read with your own Web API key.
- **SteamGridDB**, only if you add a key: game artwork.
- **Apple iCloud**, if you're signed in, for the sync described above.

These requests go straight from your device to those services. They have their own privacy policies.

## Permissions
- **Local network**: to find and connect to your PC.
- **Bluetooth**: for supported mice.
- **Photos (add only)**: to save game icons you ask for.

## Contact
Questions: open an issue at https://github.com/jmmorgado/starlight-ios/issues.
