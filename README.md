# Desktop Dog 🐾

A little Maltipoo that lives along the bottom of your Mac's screen.
Native Swift/AppKit, no dependencies.

## Build & run

Double-click **Install Desktop Dog.command**. It builds the app, installs it to
`~/Applications/Desktop Dog.app` and starts it. (Or run `./build.sh` in Terminal.)

You need Xcode or the Command Line Tools (`xcode-select --install`, one time).
Turn on **Open at Login** from the paw menu to have him start with your Mac.

## What he does

- **Lives on the bottom of the screen:** walks, trots, sits, stretches, play-bows and hops,
  in front of everything including the Dock.
- **Naps in the corner:** now and then, when he's tired, or when you've been away from the mouse
  for a couple of minutes, he trots to the bottom-left corner, turns around a couple of times,
  curls up and snoozes (Zzz). He wakes up with a big stretch.
- **Chases your cursor:** wiggle the mouse near him; he jumps at it if it's just above him.
- **Click him:** barks, jumps, gets happy. Triple-click for zoomies. Click to wake him.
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
| `Sources/Dog+Render.swift` | drawing, hearts, speech bubbles, Zzz |
| `Sources/Dog+Menu.swift` | the paw menu |
| `Sources/Sprites.swift` | frame loading and the animation table |

Art: `Resources/frames`. `Tools/extract_frames.py` cuts the sprite sheet into frames.
The sheet's walk frames weren't a real gait, so `Tools/rig_walk.py` builds the 12-frame walk
cycle from one clean frame (`Tools/walk_rig_source.png`): the four legs are cut out and swung from
the shoulders and hips in a real dog's stepping order.
