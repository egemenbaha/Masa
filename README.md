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

Press **Esc** to hide the panel. Right-click **𝓜** to turn the filter on or off without opening the panel. **Quit** closes Masa and removes the filter from every display.

Masa starts with the filter off and Paper selected at 65% intensity and 25% grain. Settings reset when you quit.

## How it works

Masa reads each display’s color transfer table and applies the filter to a copy. Every adjustment starts from the original values. Changing apps or Spaces leaves the active table in place. Turning the filter off, setting intensity to zero or quitting restores the original values if Masa still controls the table.

Only the fine grain needs a transparent window on supported displays. Clicks pass through it. Set **Grain** to **0%** to use tint and dimming without a window.

### Grain during Space transitions

The **v0.2.2 download** can briefly lose the grain when you swipe between desktops or close a full-screen window. [Build from source](#build-from-source) to try the fix.

On macOS 15.6.1, the system can omit a stationary window from the transition even when AppKit reports it as visible. The source build keeps filter windows in a temporary overlay space that stays in place during the animation. Masa releases it when the last filter window closes.

This uses undocumented CoreGraphics functions that may change in future macOS versions. If unavailable, Masa falls back to the standard window and the grain may briefly disappear. To test that fallback for one session, quit Masa and run `open ./Masa.app --args -MasaUseStandardOverlay YES` from the project root.

> [!WARNING]
> If a display cannot use a transfer table or another app takes control of it, the menu bar tooltip shows **Overlay fallback**. If the temporary overlay space is also unavailable, the entire filter can briefly disappear on that display during a switch. Turn the filter off and on to retry after closing a competing color utility.

Masa works offline. It does not capture your screen, log which apps you use, save your settings, edit your display profile or change hardware brightness. Turn the filter off for color-critical work.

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

```sh
OUT="$(mktemp -d)"
xcrun swiftc -swift-version 5 -parse-as-library \
  Sources/Filter.swift Sources/Transfer.swift Sources/OverlaySpace.swift Sources/Panel.swift \
  Tests/Check.swift Tests/Transitions.swift -o "$OUT/check"
"$OUT/check" Sources/Layout.pdf "$OUT"
```

To check the grain windows in a logged-in macOS session, use the following test. It uses real click-through windows with simulated display tables, verifies that repeated visibility checks leave the grain window in place, and checks cleanup after the last window closes. The first run requires overlay space support. The second runs the standard window fallback.

```sh
OUT="$(mktemp -d)"
xcrun swiftc -swift-version 5 -parse-as-library \
  Sources/Filter.swift Sources/Transfer.swift Sources/OverlaySpace.swift \
  Tests/Transitions.swift Tests/Overlay.swift -o "$OUT/overlay"
"$OUT/overlay"
"$OUT/overlay" -MasaUseStandardOverlay YES
```

For a visual check, choose **Dim**, set **Intensity** to **65%** and **Grain** to **100%**, and turn the filter on. Swipe slowly between a full-screen app and a desktop, reverse a swipe halfway and close the full-screen window. Check that the speckles remain visible throughout. Set grain to zero and verify that the dimming remains.
