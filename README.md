# Masa

Masa is a macOS menu bar app that adds a tint and fine grain to your screen. Preview the effect on a LaTeX equation and graph before applying it to every connected display.

**v0.2.1** · macOS 13 or later · Apple silicon and Intel · [Download Masa](downloads/Masa-0.2.zip)

> [!WARNING]
> **Known issue · Brief flicker when switching apps**
>
> The filter can briefly disappear when you press **⌘ Tab** to switch apps on the same desktop or swipe between **full-screen apps** on the trackpad. The screen may look brighter for a moment. The filter returns automatically when the transition ends.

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

Masa places a transparent overlay on each display. Clicks pass through to the app underneath. Masa keeps the overlays in place when the display list refreshes and checks their visibility when you switch apps or Spaces.

Masa works offline. It does not capture your screen, log which apps you use, or save your settings. Your display’s color profile and hardware brightness stay unchanged. Turn the filter off for color-critical work.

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

The tests render the panel offscreen, check the English accessibility labels and simulate two displays. They verify that 1,000 display list refreshes and 334 temporarily empty lists preserve the original overlays. They do not measure individual frames during macOS transitions.

```sh
OUT="$(mktemp -d)"
xcrun swiftc -swift-version 5 -parse-as-library \
  Sources/Filter.swift Sources/Panel.swift Tests/Check.swift -o "$OUT/check"
"$OUT/check" Sources/Layout.pdf "$OUT"
```
