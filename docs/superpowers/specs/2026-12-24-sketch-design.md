# Sketch: design

Status: approved 2026-12-24

## Intent

A finger-drawing app for thinking through bugs, code and system designs.
Apple Notes has the right brushes, but its drawings don't extend in every
direction the way Excalidraw's canvas does. Sketch combines the two.

## Goals

- Apple Notes' brushes and erasers, drawn with a finger
- Room to keep drawing in every direction, with zoom
- Freehand and Shapes modes
- Many drawings, stored locally, managed like notes
- Fast and smooth on an iPad Air 2

## Non-goals (first version)

Laptop sync, accounts, export, typed text, folders, arrows attached to boxes,
iPhone layout.

## Would count as failure

- Visible lag while drawing
- Losing a drawing
- Controls getting in the way of the canvas

## Constraints

- iPad Air 2 (A8X, 2 GB RAM), iPadOS 15.8.8, Dopamine rootless jailbreak
- Built on Linux with Theos and the iOS 16.5 SDK; deployment target 15.0
- No Swift compiler installed, so Objective-C with UIKit
- Nothing newer than iOS 15 may be called without an availability check

## Approaches

| Approach | Trade-off |
|---|---|
| **A. PencilKit, large canvas (picked by user)** | Apple's brushes and latency; canvas is finite, shapes are ink |
| B. Custom engine | Truly infinite with smart shapes; brushes would be imitations, most work |
| C. Excalidraw wrapper | Quickest; loses the brushes and is likely to lag |

The user picked A because brushes and smoothness matter most, and is fine with
arrows not staying attached.

## Behaviour

### Library

- Grid of thumbnails with title and modified date, newest first
- `+` creates a drawing and opens it immediately
- Tap opens; long press offers Rename, Duplicate, Delete (Delete confirms)
- Empty state points to `+`

### Canvas

- `PKCanvasView` with `drawingPolicy = anyInput`; one finger draws, two fingers
  pan and pinch-zoom
- Fixed 20,000 x 20,000 pt canvas, starting in the centre. This replaces the
  earlier "grows at the edges" idea: growing left or up would shift every stroke
  and break undo. About 10 screens are available in each direction.
- Zoom 0.1x to 4x; a button fits all content on screen
- Reopening a drawing restores position and zoom
- Apple's `PKToolPicker` supplies pen, marker, pencil, erasers, lasso, ruler
  and colours
- Top bar: back, title (tap to rename), undo, redo, fit, Freehand/Shapes switch
- Optional dot grid that follows pan and zoom, remembered between launches

### Shapes mode

- On finger lift, a pen, marker or pencil stroke is tested as a line, arrow,
  rectangle, ellipse or diamond
- A confident match is replaced by a clean stroke with the same ink, colour and
  average width; anything else stays as drawn
- Arrows are recognised when shaft and head are drawn in one stroke
- Undo restores the original rough stroke
- Freehand mode never alters a stroke

### Appearance

System fonts, materials and icons; light and dark mode follow the system.
No custom animation beyond standard UIKit transitions.

## Storage

- One folder per drawing under `/var/mobile/Documents/Sketch/<uuid>/`:
  `drawing.data` (PencilKit), `meta.json` (title, dates, viewport), `thumb.png`
- Autosave 1 second after the last change, and on leaving or backgrounding
- Atomic writes off the main thread, in order; thumbnails also off-main
- An unreadable drawing shows an error and is never overwritten
- Uninstalling or updating the app leaves drawings in place

## Parts

| Part | Responsibility |
|---|---|
| `SketchStore` | Load, save, list, duplicate and delete drawings |
| `LibraryViewController` | Grid and note actions |
| `CanvasViewController` | Canvas, tool picker, top bar, autosave |
| `ShapeRecognizer` | Pure geometry: points in, shape or nothing out |
| `DotGridView` | Background grid |

## Install

Rootless `.deb` installed over SSH through USB. The app needs the jailbreak
active: after a reboot, rerun Dopamine before opening it. Drawings are unaffected.

## Verification

First build a bare canvas and check on the iPad that finger drawing feels smooth
at the full canvas size and at both zoom limits. If it doesn't, shrink the canvas
before building the rest.

Then check: recogniser tests on sample strokes run on Linux; save and reopen;
force-quit soon after drawing; undo after a snap; dark mode; rotation; and a
dense drawing of about 1,000 strokes.
