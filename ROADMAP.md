# Desk Control: roadmap

## Later: sync between Macs with Firebase

**Goal:** sign in on several Macs and see one combined history. Goals and settings sync too.

**Why Firebase rather than iCloud:** iCloud only syncs Macs signed into the same Apple ID, and many people use a work Mac with a different Apple ID (or none).

### Setup to do in the Firebase console
1. Create a project, e.g. `desk-control`. Google Analytics can stay off.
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

### Note
Work Macs: some companies don't allow personal apps or sending data (even just desk heights and minutes) to outside services.

## Jiecang desk support (experimental, needs a real desk to test)

The app now has a second driver for Jiecang-based desks with Bluetooth: Uplift with the *Uplift Connect* adapter, Desky, Omnidesk, Maidesite and others. The code is in `Sources/DeskControl/DeskDrivers.swift`. The protocol comes from community projects (librick/uplift-ble, C-Lock/desk_control, uplift_desk_controller_app, gabe565's Uplift wiki) and **hasn't been tested on real hardware**.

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
