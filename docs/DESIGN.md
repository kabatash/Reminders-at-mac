# Reminders@mac — Design

Reminders@mac is a macOS menu bar app that makes a reminder go off **when you sit down at a Mac**.
Tag a reminder's title with `@mac`, `@computer` or a particular Mac's alias (for example
`@macbookpro`), and it alerts when you unlock, wake or log in to a matching Mac.

This document explains how it works and why. The [README](../README.md) covers installing,
building and using the code.

- Display name **Reminders@mac**; product/target name `RemindersAtMac` (no `@` in bundle names).
- macOS 14 or later. Swift 6, SwiftUI inside AppKit, EventKit, iCloud key-value storage.

---

## 1. Behaviour

### 1.1 When a check runs

A **check** looks at your reminders and fires the ones that qualify. It's triggered by:

| Event | Source |
|---|---|
| Screen unlocked | `DistributedNotificationCenter`, `com.apple.screenIsUnlocked` |
| Wake from sleep (screen not locked) | `NSWorkspace.didWakeNotification` |
| Switching back to this user | `NSWorkspace.sessionDidBecomeActiveNotification` |
| Login / app launch | the app starting (it launches at login via `SMAppService.mainApp`) |

- **Coalescing:** events within 10 s count as one (waking is usually followed by unlocking).
- **Locked screen:** waking to a locked screen doesn't check; the unlock will.
- **Delay:** an optional wait after the event before checking (Immediately, 1, 2, 3, 5, 10 or 15 min;
  default 3). It's cancelled, and logged as cancelled, if the screen locks, the Mac sleeps or the user
  switches away first, or if the screen is locked when the wait ends.
- **Enabled on this Mac** off: nothing runs.
- **Remote access counts as sitting down.** Unlocking over Screen Sharing triggers a check like any
  other, and the alert then behaves exactly like any other reminder's. (macOS may silence banners while
  the display is shared unless System Settings › Notifications allows them.)

### 1.2 Which reminders qualify

A reminder fires on this Mac only if **all** of these hold:

1. It is **incomplete**.
2. It is in a **monitored list** (all lists by default).
3. Its **title**, or its **notes** if "Look for tags in Notes" is on, contains a tag that
   **matches this Mac** (§2).
4. **Due date:**
   - No due date: always qualifies.
   - With a due date, by the shared setting:
     - **Only once the due time has passed** *(default)*: qualifies when `now >= due`. Date-only
       reminders count as due from 00:00 that day.
     - **Any time:** qualifies regardless of the due date (Reminders still alerts at the due time as usual).
5. **Cooldown** (per Mac): this Mac hasn't fired it within the "Don't repeat" window
   (15, 30, 60, 120 or 240 min; default 30).

At most 10 reminders fire per check; any others are noted in the Activity tab.

### 1.3 What "fire" means

The app makes **Reminders itself** deliver the alert, so everything that watches the Reminders
database sees it: Reminders on the Mac, iPhone and Watch, and apps such as Unforgotten.

1. Add a one-off **absolute alarm**, `EKAlarm(absoluteDate: now + 15 s)`, and save the reminder.
2. Record `{reminder ID, alarm date, fired at}` locally. Alarms can't carry metadata, so this record is
   how the app knows which alarm is its own.
3. Record the time in this Mac's cooldown table.
4. **Clean up** about 10 minutes later: remove the alarm whose date matches the record (±1 s). Overdue
   records are also swept at launch and before every check. Nothing else is ever touched: not
   other alarms, the due date, or any other field.

Because the alarm syncs through iCloud, your iPhone and Watch alert too. That's intended.

#### How this was validated

Before building the engine, a throwaway "fire test" checked the mechanism on macOS 27.2.1:

- Undated, date-only and future-dated reminders: Reminders delivered the alarm on time with a normal
  banner. No temporary due date was needed. (macOS can add about 10 s when "Summarise notifications"
  is on.)
- Unforgotten picked up the alarm and alerted an Apple Watch on time in every test.
- After cleanup, every reminder was exactly as before.

#### Known limitation: an overdue reminder with an outstanding alert

If a reminder's **own** due-time alert has already fired and is still sitting in Notification Centre,
the Mac's Reminders treats the new alarm as a repeat and posts it to **Notification Centre only**, with no
banner. Other devices and apps (iPhone, Watch, Unforgotten) still alert. **Dismissing** the old
notification (✕ or swipe) clears this; *clicking* it (which opens Reminders) does not. The app doesn't
work around it, because that would mean changing the reminder's own alarms.

When a notification is dismissed, Reminders may delete the app's already-fired alarm itself. Cleanup
treats "our alarm is already gone" as success.

#### Diagnosing "it didn't alert"

1. Check System Settings › Notifications › Reminders (alert style, and "when mirroring or sharing the
   display" if you use Screen Sharing).
2. Reminders' own decision:
   `log show --last 10m --predicate 'subsystem == "com.apple.reminderkit" AND category == "alarmEngine"'`
   (look for `bannerBehavior`).
3. Delivery: `log show --last 10m --predicate 'process == "usernoted"'` (look for `alertStyle` and `effectiveStyle`).
4. The app's own log: `log show --last 10m --predicate 'subsystem == "com.kabatash.RemindersAtMac"' --info`.

---

## 2. Matching

### 2.1 Tags

A **tag** is an `@` at the start of a word, followed by letters, digits, `-` or `_`:

```
(?<![\p{L}\p{N}_.@])@([\p{L}\p{N}][\p{L}\p{N}_-]*)
```

- An `@` inside a word is not a tag: `anna@example.com` is ignored.
- Trailing punctuation isn't part of the tag: `Call bank @mac.` gives `mac`.
- Tags can be anywhere in the title.

Real Reminders **#tags** aren't used, because EventKit doesn't expose them.

### 2.2 Normalising

Tags and aliases are compared after **normalising**: lowercase, then keep only letters and digits.
`@MacBook-Pro`, `@macbookpro` and `@macbook_pro` are all the same.

### 2.3 Decision

For the tags found in a reminder:

1. Any tag is a **generic tag** (default `@mac` and `@computer`; editable and synced): fire on **every** Mac.
2. Otherwise, any tag is one of **this Mac's aliases** (including its network name): fire **here**.
3. Otherwise (another Mac's alias, an unknown tag, or no tag): **do nothing**. This keeps other
   uses of `@` from interfering.

### 2.4 Macs and aliases

Apple doesn't expose the list of Macs on an Apple ID, so each Mac running the app **registers itself**
in the synced settings.

- **Mac ID:** the hardware UUID, salted and hashed with SHA-256; the raw UUID never leaves the Mac.
  If it can't be read, a random ID is kept in UserDefaults instead.
- **Default alias:** the computer name with any leading possessive removed, then normalised.
  `Anna's MacBook Pro` becomes `MacBook Pro`, which becomes `@macbookpro`. No alias is added if it would
  just repeat the network name.
- **Network name:** the Bonjour name (e.g. `Annas-MacBook-Pro`). It always matches, can't be removed,
  and is shown as a grey chip.
- **Model:** the marketing name (e.g. "MacBook Air (M2, 2022)") from the IO registry, used for display.
- Any Mac's aliases can be added or removed from any Mac.
- **Conflicts:** if two Macs share an alias, the Macs tab shows a warning. Both fire until one is removed.
- **Forget this Mac** removes another Mac's record. It re-registers if the app runs there again.
- `lastSeen` is refreshed at most hourly, to stay well inside iCloud key-value rate limits.

---

## 3. Settings

| Setting | Default | Scope |
|---|---|---|
| Enabled on this Mac | On | This Mac |
| Launch at login | On | This Mac (`SMAppService`) |
| Wait after unlocking | 3 min | All Macs |
| Don't repeat the same reminder for | 30 min | This Mac |
| Reminders with a due date | Only once due | All Macs |
| Monitor all lists | On | All Macs |
| Monitored lists | (used when "all" is off) | All Macs, stored as `{listTitle, accountTitle}` |
| Tags for every Mac | `@mac`, `@computer` | All Macs |
| Look for tags in Notes | Off | All Macs (the title is always searched) |
| Macs and aliases | automatic | All Macs |

**Lists** are remembered by name and account, because calendar identifiers differ between Macs. Each Mac
also remembers its own calendar IDs, so a **renamed** list stays monitored. Turning "Monitor all lists"
off starts with every list ticked, and unticking a list while it's on switches it off, so what's shown
always matches what's monitored.

### 3.1 Sync

`NSUbiquitousKeyValueStore` (iCloud key-value storage):

- `settings.v1`: JSON of the shared settings. Unknown or missing keys are tolerated, so different app
  versions can share it.
- `mac.<id>`: JSON `{id, name, model, aliases[], networkName, lastSeen}` for each Mac.
- Changes from other Macs arrive through `didChangeExternallyNotification`. The last writer wins, per key.
- Per-Mac data stays in UserDefaults and is never synced: enabled, cooldown, the cooldown table, alarm
  records, list IDs, and the activity log (last 50 entries).
- iCloud signed out: the store keeps working locally and syncs later.
- **Builds without a developer team** (ad-hoc signed) have no iCloud entitlement. The app detects this
  and keeps settings on that Mac only (`UserDefaultsKeyValueStore`), and the footer says so.

---

## 4. User interface

### 4.1 Menu bar

- A template icon of a Mac with a tick, which adapts to light and dark menu bars. **Clicking it opens
  Settings**; there's no menu. It dims when the app is disabled on this Mac or has no Reminders access.
- The app is `LSUIElement`, so it has no Dock icon. Opening the app again (Finder, Spotlight) shows Settings.

### 4.2 Settings window

An `NSTabViewController` with toolbar-style tabs, each an `NSHostingController` holding a SwiftUI form.
(SwiftUI's `Settings` scene is awkward to open from a status item in an `LSUIElement` app.) The footer
on every tab says whether settings are synced, and has a **Quit** button.

| Tab | Contents |
|---|---|
| **General** | This Mac: Enabled, Launch at login. When you sit down: wait after unlocking, don't repeat for. Due-date rule with examples. |
| **Lists** | Monitor all lists; lists grouped by account with colour dot and checkbox; "This Mac only" for On My Mac lists. |
| **Tags** | Tags for every Mac (add/remove); look for tags in Title (always) and Notes; live examples of how matching works on this Mac. |
| **Macs** | A card per Mac: icon, name, model, last seen, alias chips, network name, add alias, forget. Conflict warning. |
| **Activity** | Matching reminders with status (Will fire / Again in N min / From HH:MM), **Test now**, and recent history. |

### 4.3 First run

- Reminders access is requested at first launch. If it's denied, Settings opens with a banner and a
  button to System Settings › Privacy & Security › Reminders, and the menu bar icon is dimmed.
- If the app isn't in Applications, it offers to help move it (§6.3).
- Launch at login is turned on, and the Mac registers itself.

---

## 5. Icon

A generic white desktop Mac (not Apple's logo) with a bold green tick breaking out past the top-right
corner of the screen. A gap is cut out of the Mac where the tick crosses it. The background is a
blue-to-indigo gradient.

- **App icon:** an Icon Composer file (`RemindersAtMac/Resources/AppIcon.icon`) with a translucent "glass"
  Mac layer and a tick layer, so macOS applies Liquid Glass and its dark and tinted variants. Xcode
  also produces an `.icns` for older systems.
- **Menu bar icon:** an outline Mac with the tick, as an 18 pt template PDF.
- Both are generated by `scripts/make-icons.swift`.

---

## 6. Technical notes

### 6.1 Architecture

```
RemindersAtMacCore   Foundation only: TagParser, Matcher, DueRule, CooldownTable, AliasDeriver,
                     Qualifier, TriggerGate, settings models, MacRegistry, CheckConfig.
RemindersAtMacKit    ReminderService (actor; EventKit fire and cleanup), TriggerMonitor,
                     SettingsStore + KeyValueStore, ActivityLog, LoginItem, ThisMac, Engine.
RemindersAtMac app   AppDelegate, status item, Settings window (SwiftUI tabs), MoveToApplications.
```

All decisions are in the core, with no EventKit, so they're unit-tested directly. EventKit runs on one
actor with a single `EKEventStore`.

### 6.2 Security and privacy

- **App Sandbox** with only Reminders access (`personal-information.calendars`) and, for team-signed
  builds, iCloud key-value storage. Hardened Runtime. No network access, and no other entitlements.
- The app reads reminders and adds or removes its own temporary alarm. It doesn't change anything else.
- Reminder titles are kept only on the Mac (activity log) and are logged as *private* in the system log.
- What syncs through your iCloud: settings, list names, and each Mac's name, model, aliases, network
  name and a hashed ID.

### 6.3 Moving to Applications

A sandboxed app can't reliably copy itself: anything it writes is quarantined, and macOS would run the
copy from a randomised, read-only location ("app translocation"). So when it's opened outside
`/Applications` or `~/Applications`, the app offers **Show in Finder**. That opens the Applications
folder and reveals the app, explains the drag, and quits. The release DMG has an Applications shortcut,
so installing from it is one drag.

### 6.4 Development launch arguments

| Argument | Effect |
|---|---|
| `-skipLaunchCheck YES` | Development run: no check at launch, never registers the login item (`scripts/build.sh run`). |
| `-initialTab N` | Open Settings on tab N (0 General … 4 Activity). |
| `-unregisterLoginItem YES` | Remove this copy's login item and quit. |
| `-demoData YES` | Show example data for screenshots, held in memory; nothing real is read, written or fired. |

---

## 7. Out of scope

- Real Reminders #tags (not available through EventKit or AppleScript).
- A menu in the menu bar item (a click opens Settings).
- Snooze and complete actions (Reminders' own notification handles those).
- An iOS companion app.
