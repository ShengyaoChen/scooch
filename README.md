<p align="center"><img src="Icon/Scooch.png" width="128" alt="Scooch icon"></p>

<h1 align="center">Scooch</h1>

<p align="center">A tiny Mac menu bar app for flipping between two or three windows that all deserve the big spot.</p>

<p align="center"><img src="docs/swap.gif" width="800" alt="Clicking the strip at the edge of the screen slides that window in and pushes the other one out"></p>

## Why you might want it

Split screen gives each window half the room, which is usually not enough for either. Stacking
them means digging for the one underneath.

Scooch gives one window most of the screen and parks the other at the edge, with a strip still
showing. Need the other one? Click the strip. It slides in, the first one scooches over, and
you keep going.

It's handy for notes and a browser, code and docs, or a video call and whatever you're really
working on.

## How it works

### 1. Drag two windows to the top corners

One to the top left, one to the top right. When an outline shows up, let go.

<img src="docs/pair.gif" width="700" alt="Dragging one window to the top left and another to the top right pairs them">

### 2. Click the strip to swap

That's the whole trick. There are no shortcuts to memorize. To take a window out, drag it down,
away from the top.

### 3. Got a third window? Drop it in the middle

Drag it to the top middle, just below the menu bar. Now you have a strip on each side: click
right to scooch right, click left to scooch left.

On the left or right window, the one at the far end still peeks out as a thin sliver at the edge.
Click it to jump straight there.

<img src="docs/three.gif" width="700" alt="Dropping a third window at the top middle, then clicking the strips to slide between them, including straight from one end to the other">

### 4. Just want it big? Hold Command

Hold **Command** while you drop a window in one of those spots, or anywhere along the left or right
edge. It gets the same size and place, but it isn't paired, so nothing slides around.

### 5. Make it yours

Click the menu bar icon and drag the **Width** slider to choose how much room the front window
gets, anywhere from 60% to 95%. Your windows follow along as you drag.

<img src="docs/width.gif" width="700" alt="Dragging the Width slider in the Scooch menu resizes both windows live">

You can also:

- pick a fast, default or slow slide
- have Scooch open when you log in
- hide the menu bar icon (open Scooch again to bring it back)

<sub>The apps in these clips are made up. The moves are Scooch's own.</sub>

## Plays nicely with your Mac

- **Several Desktops?** Each one can have its own set of windows.
- **Several monitors?** Each one gets its own set and its own width.
- **Like macOS window snapping?** Keep it. Scooch leaves the screen edges to macOS, unless you hold Command.
- **Private.** Scooch never goes online, and it doesn't record your screen or what you type.

## Get it

1. Download the DMG from the [Releases page](../../releases) and drag Scooch to Applications.
   Or use [Homebrew](https://brew.sh):

   ```sh
   brew tap ShengyaoChen/scooch https://github.com/ShengyaoChen/scooch
   brew install --cask shengyaochen/scooch/scooch
   ```

2. Open it. macOS will block it the first time, because Scooch isn't notarized by Apple.
   Go to **System Settings > Privacy & Security** and click **Open Anyway**.
3. Turn Scooch on under **System Settings > Privacy & Security > Accessibility**. That's the
   permission macOS requires before an app can move other apps' windows.

You'll need an Apple silicon Mac with macOS 14 or later. So far it's only been
tested on macOS 27.
