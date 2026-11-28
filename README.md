<p align="center">
  <img src="Design/Icon/preview.png" width="160" alt="Reminders@mac icon: a Mac with a green tick">
</p>

<h1 align="center">Reminders@mac</h1>

<p align="center">
  Make a reminder go off <b>when you sit down at your Mac</b>.<br>
  Tag it <code>@mac</code>, and it alerts the next time you unlock, wake or log in.
</p>

---

Reminders can alert you at a time or a place, but not "when I'm next at my computer". Reminders@mac
adds that. It's a small menu bar app that watches for you sitting down at a Mac and then makes
Reminders itself deliver the alert. That means it also reaches your iPhone and Apple Watch, and apps
built on Reminders such as Unforgotten.

- **`@mac` or `@computer`** fires on whichever of your Macs you sit down at.
- **A Mac's own alias** (e.g. `@macbookpro`, `@studio`) fires only on that Mac.
- Anything else with an `@` (`@home`, `anna@example.com`) is ignored.

```
Pay invoice @mac                   → alerts on the next Mac you unlock (once it's due)
Update Xcode @macbookpro           → only on the MacBook Pro
Export the video @studio           → only on the Mac Studio
```

<p align="center">
  <img src="docs/images/activity.png" width="410" alt="Activity tab: matching reminders with Will fire, Again in 15 min and From 22:00 badges, and recent history">
  <img src="docs/images/macs.png" width="410" alt="Macs tab: Anna's MacBook Pro and Mac Studio with their aliases">
</p>

## Contents

- [Install](#install)
- [How it works](#how-it-works)
- [Settings](#settings)
- [Build from source](#build-from-source)
- [Use the logic in your own app](#use-the-logic-in-your-own-app)
- [Project layout](#project-layout)
- [Privacy and security](#privacy-and-security)
- [Limitations](#limitations)
- [License](#license)

## Install

1. Download **`RemindersAtMac-<version>.dmg`** from the
   [latest release](https://github.com/kabatash/Reminders-at-mac/releases/latest).
2. Open it and drag **Reminders@mac** into **Applications**.
3. Open it from Applications and allow **Full Access to Reminders** when asked.

It runs in the menu bar (look for the Mac with a tick). Click the icon to open Settings. It starts by
itself at login. The release is signed with a Developer ID and notarized by Apple.

Requirements: macOS 14 Sonoma or later. To sync settings between Macs, sign in to iCloud on each one
and install the app on each Mac you want reminders to fire on.

## How it works

1. **You sit down.** Unlocking the screen, waking the Mac (after you unlock), switching back to your
   user account, or logging in starts a check. Events within 10 seconds count as one.
2. **It waits** (3 minutes by default; you can choose anything from immediately to 15 minutes). If the
   Mac locks or sleeps again first, the check is cancelled, so a quick glance doesn't count.
3. **It checks your reminders.** A reminder fires if it's incomplete, in a monitored list, and tagged
   for this Mac. If it has a due date, it fires only once that's passed (you can change this), and not
   if this Mac fired it within the last 30 minutes.
4. **Reminders alerts you.** The app adds a one-off alarm 15 seconds ahead. Reminders delivers it like
   any other reminder alert: on the Mac, and through iCloud on your iPhone and Watch. About 10 minutes
   later the app removes that alarm again, leaving the reminder exactly as it was.

Every Mac running the app registers itself (through iCloud), so you can see your Macs and edit their
aliases from any of them. A new Mac gets an alias from its name, so "Anna's MacBook Pro" becomes
`@macbookpro`; its network name always works too.

The full design, including how the mechanism was tested, is in [docs/DESIGN.md](docs/DESIGN.md).

## Settings

| Tab | What you can do |
|---|---|
| **General** | Turn it on or off for this Mac, launch at login, the wait after unlocking, the don't-repeat time, and how due dates are treated |
| **Lists** | Monitor all lists (default) or choose some |
| **Tags** | The tags that fire on every Mac (default `@mac`, `@computer`); whether to look in notes too; live examples |
| **Macs** | Each of your Macs with its aliases: add, remove, or forget a Mac you no longer use |
| **Activity** | What would fire right now, a **Test now** button, and recent history |

"This Mac only" settings stay on each Mac. The rest sync through iCloud.

<details>
<summary>Screenshots of every tab</summary>
<br>
<p>
  <img src="docs/images/general.png" width="410" alt="General tab">
  <img src="docs/images/lists.png" width="410" alt="Lists tab">
  <img src="docs/images/tags.png" width="410" alt="Tags tab with live matching examples">
  <img src="docs/images/macs.png" width="410" alt="Macs tab">
  <img src="docs/images/activity.png" width="410" alt="Activity tab">
</p>
</details>

## Build from source

You need **Xcode 26** or later (for the Icon Composer app icon) and
**[XcodeGen](https://github.com/yonaskolb/XcodeGen)**:

```sh
brew install xcodegen
git clone https://github.com/kabatash/Reminders-at-mac.git
cd Reminders-at-mac
scripts/build.sh run        # build and launch
```

Or run `xcodegen generate`, open `RemindersAtMac.xcodeproj` and press ▶︎.

**No Apple Developer account is needed.** The default build is signed to run locally on your Mac.
It has everything except iCloud sync, so settings stay on that Mac (the footer in Settings says so).

To **sync settings between your Macs**, sign with your own (paid) developer team:

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig
# set DEVELOPMENT_TEAM and a bundle ID of your own (APP_BUNDLE_ID) in Config/Local.xcconfig
scripts/build.sh run
```

`Config/Local.xcconfig` is git-ignored. With a team set, `scripts/release.sh` builds a Developer ID
signed, notarized `.dmg` and `.zip` into `dist/`, using the Apple account signed in to Xcode.

Other commands:

```sh
scripts/build.sh test                     # unit tests (swift test)
swift scripts/make-icons.swift "$PWD"     # regenerate the app and menu bar icons
```

`scripts/build.sh run` starts a *development run*: it doesn't fire reminders at launch and never
becomes the login item. Unlock and wake still work, and so does **Test now**.

To take screenshots with example data (nothing real is read, written or fired):
`open RemindersAtMac.app --args -demoData YES -initialTab 4` (tabs 0–4).

## Use the logic in your own app

The decision-making is a Swift package you can use on its own. Add this repository as a dependency:

```swift
// Package.swift
.package(url: "https://github.com/kabatash/Reminders-at-mac.git", from: "1.0.0"),
// …
.product(name: "RemindersAtMacCore", package: "Reminders-at-mac"),   // pure logic
.product(name: "RemindersAtMacKit",  package: "Reminders-at-mac"),   // optional macOS runtime
```

**`RemindersAtMacCore`** has no dependencies beyond Foundation. It decides whether a reminder should fire:

```swift
import RemindersAtMacCore

let matcher = Matcher(genericTags: ["@mac", "@computer"],
                      thisMacAliases: ["macbookpro", "annasmacbookpro"],
                      otherMacAliases: ["studio"])
let qualifier = Qualifier(matcher: matcher, dueRule: .onlyOnceDue,
                          searchNotes: false, cooldownMinutes: 30)

let reminder = ReminderSnapshot(id: "123", title: "Pay invoice @mac",
                                due: DateComponents(year: 2026, month: 11, day: 28, hour: 22))
switch qualifier.status(of: reminder, now: .now, cooldown: CooldownTable()) {
case .willFire:                print("fire it")
case .notDueUntil(let date):   print("not before \(date)")
case .coolingDown(let until):  print("fired recently; again after \(until)")
case .notMatched, .completed:  break
}

TagParser.tags(in: "Call bank @mac.")                          // ["mac"]
AliasDeriver.defaultAlias(computerName: "Anna's MacBook Pro")   // "macbookpro"
```

**`RemindersAtMacKit`** is the macOS runtime: `ReminderService` (an actor that fires through EventKit
and cleans up), `TriggerMonitor` (unlock/wake/login with delay and cancel), `SettingsStore` (iCloud
sync and the Mac registry), and `Engine`, which wires them together. A minimal menu bar app could be:

```swift
import RemindersAtMacKit

let engine = Engine(settings: SettingsStore(kvs: makeDefaultKeyValueStore(), thisMacID: ThisMac.id()))
engine.start(isDevelopmentRun: false)   // asks for Reminders access, then fires on unlock
```

Your app needs the Reminders usage descriptions (`NSRemindersFullAccessUsageDescription`) and, if
sandboxed, the `com.apple.security.personal-information.calendars` entitlement. See
`RemindersAtMac/Entitlements` and `project.yml`.

## Project layout

```
Package.swift                 Swift package: RemindersAtMacCore + RemindersAtMacKit
Sources/RemindersAtMacCore/   pure logic (unit-tested)
Sources/RemindersAtMacKit/    EventKit / AppKit runtime
Tests/                        unit tests (swift test)
RemindersAtMac/               the app: AppDelegate, Settings window (SwiftUI), icons, entitlements
project.yml                   XcodeGen spec for RemindersAtMac.xcodeproj
Config/                       signing (Signing.xcconfig, Local.xcconfig.example)
scripts/                      build.sh, release.sh, make-icons.swift
docs/                         DESIGN.md (how and why), TESTING.md (checklist)
Design/Icon/                  icon layers and preview
```

## Privacy and security

- Runs in the **App Sandbox** with only **Reminders** access (plus iCloud key-value storage in
  team-signed builds). Hardened Runtime. **No network access**, no analytics.
- It reads your reminders and adds or removes only its own short-lived alarm. Nothing else is changed.
- Reminder titles stay on your Mac (in the Activity history) and are marked private in system logs.
- What syncs, through your own iCloud: settings, list names, and each Mac's name, model, aliases and a
  hashed ID. The raw hardware ID never leaves the Mac.

Please report security issues privately via
[GitHub security advisories](https://github.com/kabatash/Reminders-at-mac/security/advisories/new).

## Limitations

- **Overdue reminders with an alert still showing:** if a reminder's own due-time alert is still in
  Notification Centre, the Mac's Reminders posts the new alert there silently instead of as a banner.
  iPhone, Watch and Unforgotten still alert. Dismissing the old notification fixes it.
  [More](docs/DESIGN.md#known-limitation-an-overdue-reminder-with-an-outstanding-alert).
- Real Reminders **#tags** aren't supported (EventKit doesn't expose them); tags go in the title, or
  optionally the notes.
- The alarm syncs through iCloud, so your iPhone and Watch alert too. That's by design.

## License

[MIT](LICENSE) © 2026 Robert Lee
