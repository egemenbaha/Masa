# Masa

Masa is a macOS menu bar app that adds a tint and fine grain to your screen. Preview the effect on a LaTeX equation and graph before applying it to every connected display.

**v0.2.2** · macOS 13 or later · Apple silicon and Intel · [Download Masa](downloads/Masa-0.2.zip)

On supported displays, Masa now keeps tint and dimming active when you switch apps with **⌘ Tab** or swipe between **full-screen apps** on the trackpad.

<p align="center">
  <img src="docs/Masa.png" width="440" alt="Masa’s Screen Filter panel previewing a damped oscillation with Paper selected, 65% intensity and 25% grain">
</p>

## Getting started

1. Unzip the download and open `Masa.app`. The app is locally signed and has not been notarized by Apple.
2. Click **𝓜** in the menu bar. Choose **Paper**, **Amber**, or **Dim** and adjust **Intensity** and **Grain**.
3. Click **Turn Filter On**. Changes take effect immediately while the filter is on.

Press **Esc** or **⌘W** to hide the panel and keep the filter running. Right-click **𝓜** to toggle the filter. Choose **Quit** or press **⌘Q** with the panel focused to exit Masa and remove the filter.

### Reopen the panel when the menu bar is full

[Build from source](#build-from-source) for the panel shortcut and **×** button shown above. The v0.2.2 download predates these controls.

Press **⌃⌥⌘M** (Control–Option–Command–M) from any app to show or hide the panel. If macOS declines that shortcut, Masa tries **⌃⌥⇧M**. The panel header shows the available shortcut. You can also double-click `Masa.app` in Finder to reopen the panel. Click **×** to hide it without changing the filter.

Masa requests a spot toward the right of the menu bar. Hold **⌘** and drag **𝓜** to move it. macOS remembers the position and may hide the icon when space is limited.

Masa starts with the filter off and Paper selected at 65% intensity and 25% grain. Settings reset when you quit.

## How it works

Masa reads each display’s color transfer table and applies the filter to a copy. Every adjustment starts from the original values. Changing apps or Spaces leaves the active table in place. Turning the filter off, setting intensity to zero or quitting restores the original values if Masa still controls the table.

Only the fine grain needs a transparent window. Clicks pass through it. macOS can briefly hide that texture during a transition. Set **Grain** to **0%** to use tint and dimming without a window on supported displays.

> [!WARNING]
> If a display cannot use a transfer table or another app takes control of it, the menu bar tooltip shows **Overlay fallback**. On that display the entire filter can briefly disappear during a switch. Turn the filter off and on to retry after closing a competing color utility.

Masa works offline. It does not capture your screen, log which apps you use, save your filter settings, edit your display profile or change hardware brightness. Turn the filter off for color-critical work.

## Build from source

With Xcode Command Line Tools installed, run this command from the project root.

```sh
bash Sources/build.sh
```

The script creates `Masa.app`. If that path already exists, choose another output path.

```sh
bash Sources/build.sh "$PWD/Masa-local.app"
```

The project includes [Layout.pdf](Sources/Layout.pdf), so the build works without TeX. If you edit [Layout.tex](Sources/Layout.tex), regenerate the PDF with Tectonic before building.

```sh
tectonic -o Sources Sources/Layout.tex
```

## Run the tests

The tests render the panel offscreen and simulate two displays without changing your screen. They check 2,000 focus and Space events with hidden windows, display list changes, calibration, all three presets, fallback and restoration. These tests do not measure physical screen brightness.

To test global shortcut registration, run `"$OUT/check" --shortcut` in a logged-in macOS session after compiling the test below. Quit Masa first to free its shortcut. The test sends events only to its own process.

```sh
OUT="$(mktemp -d)"
xcrun swiftc -swift-version 5 -parse-as-library \
  Sources/Filter.swift Sources/Transfer.swift Sources/Panel.swift \
  Tests/Check.swift Tests/Transitions.swift -o "$OUT/check"
"$OUT/check" Sources/Layout.pdf "$OUT"
```
