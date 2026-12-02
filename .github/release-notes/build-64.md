The keyboard follows the PC, a keyboard for the controller, and the PC's cursor drawn on your device.

## Keyboard

- **Opens by itself** (Rubylight): tap a text field on the PC and the keyboard opens, of the right type (numbers, email, web address, password without suggestions…); it closes when the field loses focus. Close it on a field and it stays closed for that field until another one gets the focus.
- **With touch:** the iOS keyboard. To dictate, use its microphone.
- **With a controller:** a Liquid Glass keyboard at the bottom of the screen, with the focus on a key. ✕ types, □ deletes, R2 shift, L2 symbols and numbers, Options Enter, ○ closes. Hold △ to dictate (in the iOS keyboard's language): the text goes to the PC when you let go; or choose 🎤 and press ✕. Touch the screen and the iOS keyboard takes over.
- **Open it yourself, with any PC:** Keyboard in the ••• menu, or hold Select (as long as Start for the menu): a glass ball rises at the bottom centre and becomes the keyboard. For games that draw their own text boxes, which the PC can't see. A tap on Select still reaches the game.

## Cursor drawn on your device (Rubylight)

- When the PC offers it, it leaves the cursor out of the video and Starlight draws it, moving as soon as the PC moves it, without waiting for the video.
- Hidden when the stream starts. It shows while you use a mouse or trackpad, or a finger in trackpad mode, and hides while you play with a controller.
- The PC offers it with Desktop Duplication capture or Rubylight's virtual display with a supporting driver; otherwise the cursor stays in the video, as before.

## Under the hood

- Starlight now reads the messages Rubylight sends inside the stream, through a small patch to Moonlight's streaming core that the build applies (`patches/`). Other PCs see no change.
