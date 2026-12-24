# Sketch

A finger-drawing app for working through bugs, code and system designs. It has Apple Notes' brushes and a canvas
with room in every direction, on a jailbroken iPad Air 2 running iPadOS 15.
Apple notes has the right brushes, but its drawings don't extend in every direction the way Excalidraw's canvas does. Sketch combines the two.

![A job queue diagram drawn in Sketch, with Apple's tool picker below it](docs/images/canvas.png)

*Sketch running on the iPad. The diagram was drawn by a script: shaky simulated finger strokes for the boxes, ellipse
and arrows, which Shapes mode cleaned up, and generated strokes for the labels.*

- Apple's pen, marker, pencil, erasers, lasso and ruler
- 20,000 × 20,000 point canvas, 0.1× to 4× zoom, optional dot grid
- Shapes mode turns rough lines, arrows, rectangles, ellipses and diamonds into clean ones
- Many sketches, autosaved on the iPad, with rename, duplicate and delete

## Build and install

You need Linux, [Theos](https://theos.dev) in `~/theos`, Python 3, `usbmuxd`, and an iPad with a rootless jailbreak
and OpenSSH.

```sh
make check         # shape recogniser tests, run on the computer
tools/pair.sh      # once: adds your SSH key to the iPad's root account
tools/install.sh   # clean build, package, install over USB
```

After the iPad reboots, run the jailbreak again before opening Sketch. Sketches are stored in
`/var/mobile/Documents/Sketch` and survive updates and uninstalling.

---


# How it was built

## 1. Choosing an approach

Apple Notes has great brushes, but its drawings don't extend in every direction. Excalidraw has the canvas, but not
the brushes. There were three ways to combine them:

| Option | Why or why not |
|---|---|
| **PencilKit** | Apple's own drawing engine, available to any app. Same brushes, low latency. **Chosen.** |
| Custom engine | A truly infinite canvas, but the brushes would be imitations |
| Excalidraw in a web view | Quickest, but no Apple brushes and likely to lag on an A8X |

The full design is in [docs/superpowers/specs](docs/superpowers/specs/2026-12-24-sketch-design.md).

## 2. Building an iPad app without a Mac

Theos supplies an iOS `clang`, a linker, the iOS 16.5 SDK and `ldid` for signing, all on Linux. There was no Swift
compiler in that toolchain, so the app is Objective-C and UIKit, plus one plain C file.

| File | Job |
|---|---|
| `SketchStore` | Files on disk, on one background queue |
| `LibraryViewController` | The grid of sketches |
| `CanvasViewController` | Canvas, tool picker, shape snapping, autosave |
| `ShapeRecognizer.c` | Points in, clean shape out. No Apple code, so it can be tested on Linux |
| `DotGridView` | The background grid |

### The canvas

The first idea was a canvas that grows when you reach an edge. Growing left or up means shifting every existing
stroke, which breaks undo. A large fixed canvas that opens in the middle feels much the same and never moves anything.

### Shapes mode

PencilKit has no public API for snapping shapes, so Sketch does it when a finger lifts:

1. Resample the stroke to 96 evenly spaced points.
2. **Line:** the path is barely longer than the distance between its ends.
3. **Arrow:** a straight shaft, then a short tail that touches both sides of it near the tip.
4. **Closed shape:** measure the average distance to a rectangle, ellipse and diamond of the same size, in both
   directions, and take the best fit if it is close enough.
5. Replace the stroke with a clean one using the same ink and average width.

PencilKit paths are B-splines, which round off corners. Repeating a corner point three times makes it sharp. The swap
happens one run-loop turn after the stroke ends, so the first undo brings back the rough version.

### Performance

- PencilKit handles live strokes; Freehand mode adds no processing to them.
- Loading, saving, and creating and decoding thumbnails happen off the main thread. Autosaves run at low priority.
- The dot grid is one tiled layer. Panning and zooming change its transform and redraw nothing.
- With the grid off, the canvas is opaque, which avoids blending a full-screen layer.

## 3. Getting it onto the iPad over SSH

The iPad is connected by USB. `usbmuxd` can forward a connection to any port on it, usually through `iproxy`, which
wasn't installed. `tools/usbssh.py` speaks the same protocol in a few lines and acts as an SSH `ProxyCommand`:

```
ssh → usbssh.py → usbmuxd → USB cable → sshd on the iPad
```

`tools/install.sh` then does the rest:

1. Build and sign the app with Theos.
2. Pack it into a `.deb` with `tools/deb.py`. A rootless jailbreak can't modify the system volume, so files go under
   `/var/jb` and the architecture is `iphoneos-arm64`.
3. Stream the package over SSH and install it with `dpkg -i`.
4. The package's `postinst` runs `uicache`, which puts the icon on the Home Screen.

## 4. What went wrong

### Packaging failed

Theos's packager, `dm.pl`, needs the Perl module `Archive::Tar`, which wasn't installed. A `.deb` is only an `ar`
archive holding two tarballs, so `tools/deb.py` writes one directly.

### Arrows were recognised about half the time

The code took the point farthest from the start as the tip. Drawing an arrowhead passes through the tip twice, and
sometimes the second pass was slightly farther away. Using the first peak took the worst arrow case from 98 to 198 out
of 200.

### The brushes did nothing

The app opened, the tool picker appeared, and drawing left no mark. The saved file held an empty drawing, so strokes
were being lost before saving. The system log had the reason:

```
System Policy: Sketch deny(1) iokit-open-user-client AGXDevice
System Policy: Sketch deny(1) iokit-open-user-client IOSurfaceRootUserClient
Failed to create an IOAccelDevice
```

PencilKit renders with Metal, and iPadOS was refusing this app access to the GPU. PencilKit logged "Began drawing" and
"Ended drawing", but no stroke came out. App Store apps get this access from their sandbox. An app installed by a
jailbreak has to ask for it in [`entitlements.plist`](entitlements.plist):

```xml
<key>com.apple.security.iokit-user-client-class</key>
<array>
    <string>AGXDevice</string>
    <string>IOSurfaceRootUserClient</string>
    <!-- and related classes -->
</array>
```

### The fix seemed not to work

The same denials came back. Theos doesn't sign the app again when only the entitlements change, so the iPad was still
running the old signature. `tools/install.sh` now always does a clean build. To see what was really signed:

```sh
ldid -e .theos/_/Applications/Sketch.app/Sketch
```

### Then it crashed

With GPU access, PencilKit crashed in `PKRendererVSyncController`, which syncs drawing to the display. One denial was
left in the log, `IOMobileFramebufferUserClient`. Adding it to the list made the brushes work.

### A bug that wasn't there

To test without a person drawing, a temporary build sent simulated touches to the app. It reported that the plain
canvas worked and the real screen didn't. Turning off each part of the screen in turn changed nothing, because the
fault was in the test: it registered each touch before giving it a view, so no gesture ever received it.

## 5. Where it ended up

Measured on the iPad Air 2 with simulated touches:

| Check | Result |
|---|---|
| Freehand | Stroke left untouched |
| Shapes, undo, redo | First undo restores the rough stroke, second removes it; redo reverses both |
| Drawing at 0.1× and 4× zoom | Works |
| 1,000 strokes: draw, pan, zoom, snap | Longest gap between frames 22 ms, against 16.7 ms at 60 fps |
| Save and reload | All 1,002 strokes came back |

The frame figures come from the app's main thread. They don't measure GPU time or the delay between finger and ink.

**Known limits:** the canvas is large, not infinite. Snapped shapes are ink, so arrows don't follow boxes. An arrow has
to be drawn in one stroke. There is no typed text, folders or export.
