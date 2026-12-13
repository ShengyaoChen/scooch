<img src="Icon/A.png" width="128" alt="Scooch icon">

# Scooch

A small macOS menu bar app that pairs two windows. One takes most of the screen and the other
is pushed off the edge until only a strip shows. Click the strip and they slide across and
swap places.

## Use

- **Pair:** drag a window to the top-left corner area, and another to the top-right. An outline
  shows where it will land.
- **Swap:** click the strip.
- **Take a window out:** drag it away from the corners. Or choose *Unpair and Restore* in the menu.

The menu also has the window width (51–99%, separately for each monitor), animation speed,
Open at Login, and hiding the menu bar icon. Open the app again to bring the icon back.

Every monitor and every Desktop can have its own pair. Screen edges, the menu bar and
Option-drags are left to macOS's own window tiling.

## Build

Needs macOS 14 or later and Xcode.

```sh
./build.sh                                  # makes Scooch.app here
ditto Scooch.app /Applications/Scooch.app   # install (quit Scooch first)
```

On first launch, allow Scooch under System Settings > Privacy & Security > Accessibility.
The build is signed with an Apple Development certificate if you have one; otherwise macOS
asks for that permission again after every build.

`./test.sh` pairs and swaps two test windows at three widths. Don't click while it runs.

## Good to know

- It uses a few private macOS calls (matching windows, Desktop numbers), so it can't go on the
  Mac App Store, and a macOS update could break it.
- With monitors side by side, a window isn't pushed onto the neighbouring one. It's tucked
  behind the front window instead, so there's no full slide in that direction.
- The bundle ID is still `local.duet.windowpair`, from the app's first name. Changing it would
  reset the Accessibility permission and settings.

## Files

| | |
|---|---|
| `Sources/DragPairing.swift` | Follows window drags and fills the slots |
| `Sources/Stage.swift` | One pair: layout, swapping, letting go |
| `Sources/Slide.swift` | The animation |
| `Sources/Window.swift` | Controls other apps' windows through Accessibility |
| `Sources/MacTiling.swift` | Stays out of the way of macOS tiling |
| `Sources/main.swift` | Menu and app setup |
| `Tools/measure.swift` | Measures how smoothly two real apps slide |
| `Icon/draw.swift` | Draws the app icon |
