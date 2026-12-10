Starlight comes to Apple TV.

## Apple TV

- **Starlight for Apple TV**, the same app on the App Store as on iPhone and iPad: buy it once, get it everywhere. It installs from TestFlight on Apple TV with the Starlight name and icon, with its depth effect on the Home Screen, and a Top Shelf image.
- This first build still has Moonlight's interface on Apple TV, for pairing and streaming. Starlight's own Apple TV interface comes next, built for the TV from the ground up.

## iPad

- With the sidebar, its **PCs** section has everything the PC button has: your PCs, **Wake** or **Refresh Games** right under the chosen one, the PCs **on your network** ready to **Pair**, and Add PC by Address.
- The setup guide in landscape uses the screen: wider, centred on the screen's height.

## Fixes

- Pulling the game page down to close it closes it again, instead of bouncing back and flickering.
- Trailers play in the Home carousel again on Wi-Fi with Autoplay Trailers set to Wi-Fi Only: the iPhone could report its Wi-Fi as a costly network (with Wi-Fi Assist, for example), so they were skipped. They're still skipped on cellular data and in Low Data Mode.

## Under the hood

- Built with Xcode 26 again: the iOS 27 SDK changed the tab bar (Search joined the other tabs), the animation between tabs and closing the game page. Starlight still needs iOS 17. The move to the iOS 27 SDK comes back once those are adapted.

- Starlight's features (the library, the game menu, Steam, artwork, stream and controller settings, iCloud) now live apart from the iPhone and iPad screens, shared with the Apple TV app. Nothing changes on iPhone and iPad, except that the game menu now also offers **Continue Here** when you open it with a controller.
