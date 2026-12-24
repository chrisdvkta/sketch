# Sketch

A finger-drawing app for a jailbroken iPad (iPadOS 15, rootless). Apple's own brushes through PencilKit, on a
20,000 × 20,000 point canvas, with a Shapes mode that cleans up rough boxes, circles, diamonds, lines and arrows.

## Build and install

Needs [Theos](https://theos.dev) in `~/theos`, Python 3, and OpenSSH on the iPad.

```sh
make check         # shape recogniser tests, run on this computer
tools/pair.sh      # once: allow this computer's SSH key on the iPad
tools/install.sh   # build and install over USB
```

Drawings live on the iPad in `/var/mobile/Documents/Sketch` and survive updates and uninstalling.

The design is in [docs/superpowers/specs](docs/superpowers/specs/2026-12-24-sketch-design.md).
