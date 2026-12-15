# WattBar

A tiny macOS menu bar app that shows how many watts your charger is delivering.

It sits in the menu bar as a number like `83w`. Click it for the full picture:

<img src="screenshot.png" width="277" alt="WattBar's menu: the menu bar reads 83w, and the dropdown lists the charger's 100 W rating, 82.8 W from the charger, 73.8 W into the battery at 56%, and 10.0 W used by the Mac, above the display options, Launch at Login, and Quit.">

## What the menu bar shows

Pick one of three numbers from the menu under **Show in Menu Bar**:

| Option | What it is |
| --- | --- |
| Power from Charger | What the Mac is drawing from the charger right now (the default) |
| Battery Charge Rate | Watts going into the battery, or out of it as a negative number |
| Charger Rating | The most the charger can supply |

On battery there is no charger to report, so the menu bar shows the battery drain as a negative number, such as `-12w`. For a few seconds after unplugging it shows `…` while the battery's reading catches up.

The numbers refresh every 5 seconds, and immediately when you plug in or unplug.

The menu also has **Launch at Login** and **Quit WattBar**.

## Requirements

- An Apple Silicon Mac
- macOS 14 or later
- Xcode or its command line tools, to build

## Build and run

```bash
./build.sh
```

```bash
open build/WattBar.app
```

The build script compiles `main.swift` into `build/WattBar.app` and also makes `build/WattBar.zip`. Rebuilding replaces the app in `build/`, so copy `WattBar.app` to your Applications folder if you want to keep it, and turn on Launch at Login from that copy.

The app is signed ad hoc and is not notarized.

## Print mode

To see the current reading in a terminal without starting the menu bar app:

```bash
build/WattBar.app/Contents/MacOS/WattBar --print
```

```
powerIn: 84w  battery: 72w  adapter: 100w
Charger · 100 W max
From charger: 83.7 W
Into battery: 72.4 W · 53%
Mac is using: 11.0 W
```

## How it works

WattBar reads the battery's entry in the I/O Registry, the same data that `ioreg -rc AppleSmartBattery` prints. The whole app is one file, [main.swift](main.swift), with no dependencies beyond the system frameworks.
