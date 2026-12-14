# Kodidock 🐾

A little Maltipoo that lives along the bottom of your Mac's screen.
Native Swift/AppKit, no dependencies.

## Build & run

Double-click **Install Kodidock.command**. It builds the app, installs it to
`~/Applications/Kodidock.app` and starts it. (Or run `./build.sh` in Terminal.)

You need Xcode or the Command Line Tools (`xcode-select --install`, one time).
Turn on **Open at Login** from the paw menu to have him start with your Mac.

## What he does

- **Lives on the bottom of the screen:** walks, trots, sits, stretches, play-bows, spins and hops,
  in front of everything including the Dock.
- **Naps in the corner:** now and then, when he's tired, or when you've been away from the mouse
  for a couple of minutes, he trots to the bottom-left corner, spins around a couple of times,
  curls up and snoozes (Zzz). He wakes up with a big stretch.
- **Chases your cursor:** wiggle the mouse near him; he jumps at it if it's just above him.
- **Click him:** he jumps and gets happy. Triple-click for zoomies. Click to wake him.
- **Pet him:** rest the cursor on him for hearts.
- **Pick him up:** drag and throw him; he falls with gravity and lands.

## Never in your way

- No Dock icon and no app windows; just a paw icon in the menu bar (also on right-click of the dog).
- Clicks only hit the dog's actual pixels; everywhere else goes straight through.
- Never takes keyboard focus. Stops completely while hidden; redraws only when something changes.

## Menu

Come Here! · Play · Nap Time · Wake Up · Chase the Cursor · Size · Hide Dog · Open at Login · Quit

## Code

| File | What's in it |
|---|---|
| `Sources/App.swift` | entry point |
| `Sources/Dog.swift` | state, main loop, physics, behaviour brain |
| `Sources/Dog+Input.swift` | hover, petting, clicks, dragging the dog |
| `Sources/Dog+Render.swift` | drawing, hearts, Zzz |
| `Sources/Dog+Menu.swift` | the paw menu |
| `Sources/Sprites.swift` | frame loading and the animation table |

Art: `Resources/frames`. `Tools/extract_frames.py` cuts the sprite sheet (`Tools/sheet.png`) into frames;
`Tools/make_icon.py` builds `Resources/AppIcon.png` from the same sheet.
