# Standbar: roadmap

Planned, not built yet. In rough order:

1. [Track without a desk connection](#track-without-a-desk-connection): start standing or walking by hand.
2. [UI polish](#ui-polish) for the Mac app.
3. [Sign-in and sync with Firebase](#sign-in-and-sync-with-firebase), across Macs and later phones.
4. [iOS and Android apps](#ios-and-android-apps).
5. Ongoing: [Jiecang desk support](#jiecang-desk-support-experimental-needs-a-real-desk-to-test) needs testing on a real desk.

## Track without a desk connection

**Goal:** Standbar is useful even when no desk is connected: the desk is out of range, has no Bluetooth, or the user has none (a manual standing desk, a desk converter, a standing mat, a walking pad).

- **Start standing / Stop standing** button in the menu when no desk is connected. While it's on, standing time counts the same way as with a desk, including the pauses when the Mac is locked, asleep or idle.
- **Walking** already works without a desk (the stopwatch); keep it that way and make it as prominent as standing in this mode.
- When a desk connects, its height takes over and the manual standing mode ends, so time isn't counted twice.
- Reminders still work, and their "Stand up" action starts the manual standing mode instead of moving the desk.
- Optional: a setting "I don't have a Bluetooth desk" that hides the connection and height controls.
- Optional: mark manual time in History, so people can tell it from time measured by the desk.

## UI polish

**Goal:** make the Mac app feel finished. To decide in detail before starting; candidates:

- A cleaner menu layout with clearer grouping and spacing, and consistent sizes and colours (green for goals, blue for extra time, the icon's teal and blue as accents).
- Nicer empty and first-run states: no desk found, Bluetooth off, first launch.
- Smoother animations for the progress bars and the stopwatch (respecting Reduce motion).
- A tidier Settings window, and History charts that match the website's look.
- Check light and dark mode, larger text, and VoiceOver labels everywhere.

## Sign-in and sync with Firebase

**Goal:** sign in on several Macs (and later the iOS and Android apps) and see one combined history. Goals and settings sync too.

**Why Firebase rather than iCloud:** iCloud only syncs Macs signed into the same Apple ID, and many people use a work Mac with a different Apple ID (or none).

### Setup to do in the Firebase console
1. Create a project, e.g. `standbar`. Google Analytics can stay off.
2. Go to **Build → Authentication → Get started → Sign-in method** and enable **Email/Password**.
3. Go to **Build → Firestore Database → Create database**. Pick a nearby location (e.g. `europe-west`) and choose **production mode**.
4. Go to **Project settings → Your apps** and add a **Web app** (`</>`). Firebase Hosting isn't needed.
5. Copy **`apiKey`** (starts with `AIza…`, safe to share) and **`projectId`**, and give them to Claude to build the feature.

The free Spark plan is enough.

### How it will work
- **No Firebase SDK in the Mac app:** it talks to Firebase over its REST API (Identity Toolkit for sign-in, Firestore REST for data). This keeps the app small and the build fast. The HTML page can use the Firebase JavaScript SDK.
- **Sign-in:** email and password. Google sign-in can come later; it needs extra redirect setup on Mac.
- **Data layout:**
  - `users/{uid}`: goals, standing detection and reminder settings.
  - `users/{uid}/days/{yyyy-MM-dd}_{deviceId}`: `date`, `device`, `deviceName`, `stand` (seconds), `walk` (seconds), `updatedAt`.
  - One document per device per day, so the two Macs never overwrite each other. Reports add them up.
- **Security rules:** each user can read and write only `users/{their uid}/**`.
- **Mac app:**
  - A Sign in / Create account section in Settings.
  - Uploads about once a minute and keeps working offline.
  - The first sign-in uploads the history already on that Mac.
  - History shows the total across Macs, with a per-device breakdown.
- **HTML page (optional):** the same sign-in and History report, so it can be checked from a phone or any browser.

### Later: phones
The same account and data layout serve the [iOS and Android apps](#ios-and-android-apps). They can use the native Firebase SDKs, and each phone is just another device in `days/{date}_{deviceId}`.

### Note
Work Macs: some companies don't allow personal apps or sending data (even just desk heights and minutes) to outside services.

## iOS and Android apps

**Goal:** Standbar on the phone. Control the desk over Bluetooth when you're near it, start walking from the phone, and see your goals and history from anywhere.

- **Desk control:** phones can talk to the desk directly over Bluetooth (Core Bluetooth on iOS, the Android BLE API), using the same Linak and Jiecang protocols as `DeskDrivers.swift`.
- **Tracking:** the manual standing and walking modes (see [Track without a desk connection](#track-without-a-desk-connection)) work on the phone too.
- **Sync:** needs [Sign-in and sync with Firebase](#sign-in-and-sync-with-firebase) first, so phone and Mac share goals and history.
- **Phone extras worth considering:** a home screen or lock screen widget with today's progress, and reminders as phone notifications.
- **Tech choice, to decide:** native apps (SwiftUI for iOS, which can reuse much of the Mac code, and Kotlin with Jetpack Compose for Android) or one cross-platform codebase (React Native or Flutter).
- **Icons are ready:** `assets/icons/ios` and `assets/icons/android` (made by `assets/icons/generate.swift`).
- **Publishing:** the App Store needs a privacy policy and App Privacy details once sign-in exists; Google Play needs a Data safety form. standbar.day can host the privacy policy.

## Jiecang desk support (experimental, needs a real desk to test)

The app now has a second driver for Jiecang-based desks with Bluetooth: Uplift with the *Uplift Connect* adapter, Desky, Omnidesk, Maidesite and others. The code is in `Sources/Standbar/DeskDrivers.swift`. The protocol comes from community projects (librick/uplift-ble, C-Lock/desk_control, uplift_desk_controller_app, gabe565's Uplift wiki) and **hasn't been tested on real hardware**.

**What it does**
- Detects the desk by Bluetooth service `FF12` (characteristics `FF01` / `FF02`) or `FE60` (characteristics `FE61` / `FE62`).
- Up, down and stop.
- Reads the height from the desk's reports. It asks the desk for its unit (cm or inches); if the desk doesn't say, it tells them apart by the value range.
- Sit/Stand work by holding up or down until the target height is reached, because the "move to height" command's format is unknown.

**To check with someone who owns one**
- Is the desk found and does it connect? Note its advertised name.
- Does the height show right after connecting, or only once the desk moves?
- Is the height right in cm, including on desks set to inches?
- Do Up and Down keep moving while held and stop on release? Is there any lag?
- How far does Sit/Stand overshoot? Tune `moveTolerance` (currently 0.6 cm) if needed.
- Variants with services `00FF` / `FF00` aren't supported yet, because their characteristics aren't documented.
