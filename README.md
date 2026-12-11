# Standbar

**[standbar.day](https://standbar.day)**

A small macOS menu bar app for Bluetooth standing desks. It moves your desk, tracks how long you stand and walk each day, and reminds you when you fall behind your goals.

## Features

- **Desk controls in the menu bar:** live height, hold ▲/▼ to move, Stop, and saved **Sit** and **Stand** heights.
- **Keyboard:** while the menu is open, hold **↑ / ↓** to move the desk, **Space** to start or pause the walking stopwatch, **Esc** to stop.
- **Daily goals:** standing time is counted automatically while the desk is above your standing height. It pauses when the screen is locked or asleep, or when you've been idle for a while.
- **Walking stopwatch** for walking pads. It shows in the menu bar while it runs.
- **No desk connection needed:** with a manual standing desk, a desk converter or a desk that's out of range, press **Start standing** (or **S**) and the time counts the same way. A setting hides the desk controls and turns Bluetooth off for people without a Bluetooth desk.
- **History:** charts and stats for the last 7 to 90 days, including averages, streaks and days you met your goal.
- **Reminders:** a notification when you're behind your goal pace during your active hours. It has buttons to stand up or start walking.
- **Open at login.** The desk reconnects automatically.

## Supported desks

| Desk | Status |
|---|---|
| **Linak** Bluetooth desks, e.g. IKEA Idåsen | Supported |
| **Jiecang**-based desks with Bluetooth, e.g. Uplift with the Uplift Connect adapter, Desky | Experimental, not yet tested on real hardware |

Flexispot/LoctekMotion and Logicdata desks don't have a documented Bluetooth protocol, so they aren't supported.

If you have a Jiecang-based desk, please try it and [open an issue](../../issues) with what works and what doesn't. [ROADMAP.md](ROADMAP.md) has a short checklist.

## Install

With [Homebrew](https://brew.sh):

```sh
brew tap standbar/tap
brew trust standbar/tap
brew install --cask standbar
```

Or manually:

1. Download `Standbar.dmg` from the [latest release](../../releases/latest).
2. Open it and drag **Standbar** into **Applications**.
3. Open the app. It appears in the menu bar, not the Dock. Allow Bluetooth access when macOS asks.
4. Click the menu bar icon, then **Connect desk**, and pick your desk. The first time, press the Bluetooth button on your desk's control until its light flashes blue. No Bluetooth desk? Turn on **I don't have a Bluetooth desk** in Settings.

The app is signed and notarized by Apple. It needs macOS 13 or later and runs on Apple silicon and Intel Macs.

### Homebrew upgrade doesn't work

Standbar used to be installed from `alidoost/tap`, under the name `desk-control`. If you installed it from there, `brew upgrade --cask standbar` fails with *"Cask standbar exists in multiple taps"* or *"Refusing automatic redirect from alidoost/tap"*. Remove the old tap and upgrade:

```sh
brew update
brew untap alidoost/tap
brew upgrade --cask standbar
```

If that fails with *"App source '/Applications/Desk Control.app' is not there"*, the old app was deleted by hand. Clear Homebrew's record of it and install again:

```sh
brew uninstall --cask --force desk-control
brew install --cask standbar
```

If Homebrew says the tap is untrusted, run `brew trust standbar/tap` and try again. Your history and settings are kept in all of these cases.

## Build from source

You need Xcode (or the Xcode command-line tools) on macOS 13 or later.

```sh
./build.sh
```

This builds a universal app and a DMG in `build/`.

- If a **Developer ID Application** certificate is in your keychain, the script signs with it and notarizes using the `notarytool` keychain profile `deskcontrol`. Set `NOTARY_PROFILE=""` to skip notarization.
- `SIGN_ID=- ./build.sh` makes an ad-hoc signed build for local use.

The code layout:

| File | What it does |
|---|---|
| `Sources/Standbar/DeskDrivers.swift` | Bluetooth protocol for each desk brand |
| `Sources/Standbar/DeskController.swift` | Scanning, connecting and moving the desk |
| `Sources/Standbar/ActivityTracker.swift` | Standing and walking time, goals and the stopwatch |
| `Sources/Standbar/Reminders.swift` | Notifications when you're behind |
| `Sources/Standbar/Theme.swift` | Colours, type and button styles, from the design system |
| `Sources/Standbar/*View.swift`, `StandbarApp.swift` | The menu bar UI and the Settings and History windows |

## Releasing (maintainer)

```sh
./release.sh 1.1                     # notes from commits since the last release
./release.sh 1.1 --notes-file n.md   # or your own notes
DRY_RUN=1 ./release.sh 1.1           # check and build only, publish nothing
```

The script bumps the version, builds, signs and notarizes, then tags and pushes. It creates the GitHub release with the DMG and updates the cask in [standbar/homebrew-tap](https://github.com/standbar/homebrew-tap). Nothing is published until notarization has passed.

## Credits

The Bluetooth protocols come from community reverse-engineering work, including:
- Linak: [linak-controller](https://github.com/rhyst/linak-controller) (formerly idasen-controller)
- Jiecang / Uplift: [uplift-ble](https://github.com/librick/uplift-ble), [desk_control](https://github.com/C-Lock/desk_control), [uplift_desk_controller_app](https://github.com/Deadman96385/uplift_desk_controller_app), and [gabe565's Uplift notes](https://wiki.gabe565.com/books/esphome/page/uplift-desk-automation)

The menu uses the [Figtree](https://github.com/erikdkennedy/figtree) typeface by Erik Kennedy, under the SIL Open Font License (`Resources/Fonts/OFL.txt`).

Standbar is an independent project. It isn't affiliated with or endorsed by LINAK, IKEA, Jiecang, Uplift or any other desk maker, and it isn't LINAK's official "Desk Control" app. Brand names are used only to describe compatibility.

## License

[MIT](LICENSE)
