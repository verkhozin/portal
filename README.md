<p align="center">
  <img src="docs/portal.png" alt="Portal" width="128" />
</p>

<h1 align="center">Portal</h1>

<p align="center">Picture-in-Picture for any part of your screen — not just video.</p>

<p align="center">
  <img src="docs/portalDemo.gif" alt="Portal demo" width="600" />
</p>

Select any rectangle from any window on your Mac, and Portal pins it as a live, floating overlay that keeps updating even when the source is hidden behind other windows, on a different Space, or behind a fullscreen app.

macOS has PiP for video. Portal is PiP for everything.

## How it works

Hit **Cmd+Shift+P**, drag a rectangle over any visible window (or click to grab the whole thing), and that region becomes a borderless floating window that captures the source at 30 fps. Move the source, hide it behind ten other windows, switch to a different Space — the portal keeps drawing the live pixels.

## Use cases

- **Waiting for a download** — Steam installing a game, a large file copying in Finder, an app updating. Pin the progress bar, keep working.
- **Monitoring CI/CD** — GitHub Actions running a deploy pipeline. Pin the status area, stay in your editor.
- **Watching AI generate a response** — ChatGPT or Claude streaming an answer. Pin the response area, switch to something else.
- **Keeping a reference visible** — a Figma component, a docs snippet, a dashboard chart. Pin just the piece you need, fullscreen your editor.

## Details

- **Desktop-independent capture** — `SCContentFilter(desktopIndependentWindow:)` captures the source window's content regardless of occlusion, Space, or visibility. Only minimised windows and DRM-protected surfaces are immune.
- **Aspect-ratio locked windows** — the pin's aspect ratio is locked to the captured crop, so resizing keeps the content edge-to-edge with no letterboxing.
- **Idle-frame elision** — unchanged frames are dropped before they reach the display layer, so a static source costs nothing.
- **Cmd+drag to reposition** — hold Cmd and drag the pin to move it without affecting the source.
- **Click-through mode** — Cmd+Shift+C toggles click-through on all pins; hold Option to temporarily flip it. A thin accent border shows when click-through is active.
- **Always-on-top & opacity** — configurable per-preference, applied to all live pins in real time.

## Architecture

~2,000 lines of Swift across `App / Capture / Pin / Selection / Hotkeys / Permissions / Settings / StatusBar / Onboarding`. The app is `LSUIElement` — no Dock icon, just a menu bar item. Each pin is a borderless transparent `NSWindow` hosting an `AVSampleBufferDisplayLayer` fed by an `SCStream`. `AppCoordinator` owns global hotkeys (Carbon `RegisterEventHotKey`), click-through state, and pin lifecycle.

## Requirements

- macOS 14+
- Xcode 15+
- Screen Recording permission (requested during onboarding)

## Build & run

```bash
brew install xcodegen          # one time
xcodegen generate              # regenerates Portal.xcodeproj from project.yml
open Portal.xcodeproj          # then Cmd+R in Xcode
```

## Shortcuts

| Shortcut | Action |
|----------|--------|
| Cmd+Shift+P | Select a region to pin |
| Cmd+Shift+C | Toggle click-through on all pins |
| Option (hold) | Temporarily flip click-through mode |
| Cmd+drag on a pin | Reposition the pin |
| X button on hover | Close that pin |

## License

MIT
