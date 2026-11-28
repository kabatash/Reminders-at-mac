# Reminders@mac — Design

A macOS menu bar app that makes a reminder go off when you sit down at a Mac.
Tag a reminder's title with `@mac`, `@computer` or a specific Mac's alias, and
it fires when you unlock (or wake / log in to) a matching Mac.

- Bundle ID: `com.kabatash.RemindersAtMac`
- Display name: **Reminders@mac** (product / target name `RemindersAtMac` — no `@` in bundle names)
- Repo: `kabatash/reminders-at-mac`
- Target: macOS 14+ (developed on macOS 27, Swift 6, SwiftUI + AppKit)
- Settings mockup (source of truth for the UI): https://claude.ai/artifact/1tYoKkvFoPUAXQCaevNrLL

---

## 1. Behaviour

### 1.1 When a check runs

A **check** is triggered by any of:

| Event | Source |
|---|---|
| Screen unlocked | `DistributedNotificationCenter` → `com.apple.screenIsUnlocked` |
| Wake from sleep | `NSWorkspace.didWakeNotification` |
| Fast-user-switch back in | `NSWorkspace.sessionDidBecomeActiveNotification` |
| Login / app launch | app start (launched at login via `SMAppService.mainApp`) |

- Events within ~10 s of each other are coalesced into one check (wake is usually followed by unlock).
- **Delay:** optional wait after the event before checking (setting: Immediately / 1 / 2 / 3 / 5 / 10 / 15 min). Mirrors Unforgotten's location delay.
- **Cancel:** if the screen locks (`com.apple.screenIsLocked`), the Mac sleeps (`NSWorkspace.willSleepNotification`) or the session resigns before the delay elapses, the pending check is cancelled and logged as such.
- If "Enabled on this Mac" is off, nothing runs.
- **Remote access counts as sitting down:** an unlock over Screen Sharing / remote session triggers a check like any other. No special handling: the alert then behaves exactly like a normal reminder's (macOS may silence banners while the display is shared — same as for any reminder).

### 1.2 Which reminders qualify

A reminder fires on this Mac only if **all** of these hold:

1. It is **incomplete**.
2. It is in a **monitored list** (or "Monitor all lists" is on).
3. Its **title** (and its **notes**, if "Look for tags in Notes" is on) contains a tag that **matches this Mac** (§2).
4. **Due-date rule:**
   - **No due date** → always qualifies.
   - **Has a due date**, depending on the shared setting:
     - **Only once the due time has passed** *(default)* — qualifies only when `now >= due`. Date-only reminders (no time) count as due from 00:00 that day.
     - **Any time** — qualifies regardless of due date (Reminders still fires at the due time as normal).
5. **Cooldown** (per Mac): it has not been fired *by this Mac* within the cooldown window (default **30 min**; options 15 / 30 / 60 / 120 / 240 min).

### 1.3 What "fire" means

The app makes Reminders itself deliver the alert, so every app watching the Reminders database (Reminders, Unforgotten, Due, the iPhone, the Watch…) sees it.

1. Add a one-off **absolute alarm** to the reminder: `EKAlarm(absoluteDate: now + 15 s)`, then `eventStore.save(reminder, commit: true)`.
2. Record `{calendarItemIdentifier, alarmDate, firedAt}` locally (alarms can't carry metadata, so this is how we know which alarm is ours).
3. Record `firedAt` in the per-Mac cooldown table.
4. **Cleanup:** ~10 min later remove the alarm whose `absoluteDate` matches the recorded one (±1 s). Also sweep stale records on launch and before each check. Never touch any other alarm, the due date, or any other field.

Accepted side effect: the alarm syncs through iCloud, so the iPhone/Watch will alert too.

> ✅ **Validated in Phase 1 (28 Nov 2026, macOS 27.2.1) — decision: plain temporary absolute alarm, no fallback.**
> - Undated, date-only and future-dated reminders: Reminders fires the alarm on time with a normal banner (macOS may add ~10 s when "Summarise notifications" is on). No temporary due date needed.
> - Unforgotten picks the alarm up and alerted the Watch on time in every test, including the case below.
> - Cleanup leaves the reminder exactly as it was.
> - **Accepted limitation:** if a reminder is overdue and its *own* due-time alert already fired and is still outstanding, the Mac's Reminders (remindd) treats ours as a repeat of that alert and posts it to Notification Centre only (no banner). Unforgotten/Watch still alert. **Dismissing** the old notification (✕ / swipe) clears it — Reminders marks the reminder's alarms acknowledged and the next fire shows a banner; *clicking* it (opens Reminders) doesn't. Not worked around (would mean touching the reminder's own alarms).
> - When a reminder's notification is dismissed, Reminders itself may delete our already-fired alarm. Cleanup must treat "our alarm is already gone" as success.
> - Diagnose with `log show --predicate 'subsystem == "com.apple.reminderkit" AND category == "alarmEngine"'` (bannerBehavior) and `process == "usernoted"` (alertStyle). Check System Settings › Notifications › Reminders first.

---

## 2. Matching

### 2.1 Tokenising

A **tag** is an `@` at the start of a word, followed by letters/digits/`-`/`_`:

```
(?<![\p{L}\p{N}_.@])@([\p{L}\p{N}][\p{L}\p{N}_-]*)
```

- `@` inside a word is ignored → `anna@example.com` is not a tag.
- Trailing punctuation is not part of the tag → `Call bank @mac.` → `mac`.
- Tags can be anywhere in the title.

### 2.2 Normalising

Both tags and aliases are compared after **normalising**: lowercase, then remove everything that isn't a letter or digit. So `@MacBook-Pro`, `@macbookpro` and `@macbook_pro` are equal.

### 2.3 Decision

For the set of tags found in a reminder:

1. Any tag is in the **generic tag list** (default `@mac`, `@computer`; editable, synced) → **fire on every Mac**.
2. Else any tag is one of **this Mac's aliases** (including its network name) → **fire here**.
3. Else (another Mac's alias, or unknown tag, or no tag) → **do nothing**. This keeps other uses of `@` from interfering.

### 2.4 Macs and aliases

Apple doesn't expose the list of Macs on an Apple ID, so each Mac running the app **registers itself** in the synced settings.

- **Mac ID:** the hardware `IOPlatformUUID` (via IOKit), hashed. Fallback: a UUID generated once and stored in UserDefaults.
- **Default alias** from the computer name (`SCDynamicStoreCopyComputerName`): strip a leading possessive (`^.+?['’]s\s+`), then normalise. `Rob's MacBook Pro` → `MacBook Pro` → `@macbookpro`.
- **Network name** (`SCDynamicStoreCopyLocalHostName`, e.g. `Robs-MacBook-Pro`) always matches and isn't removable. Shown as a grey chip.
- Any Mac's aliases can be added/removed from any Mac (synced).
- **Conflict warning:** if a normalised alias belongs to two Macs, show an orange warning on the Macs tab. Both Macs fire until it's resolved.
- **Forget this Mac** removes another Mac's record (it re-registers if the app runs there again).
- `lastSeen` updated at most once an hour (to stay within iCloud KVS rate limits).

---

## 3. Settings

| Setting | Default | Scope |
|---|---|---|
| Enabled on this Mac | On | **This Mac** |
| Launch at login | On | **This Mac** (`SMAppService` state) |
| Wait after unlocking | 3 min | Shared |
| Don't repeat the same reminder for (cooldown) | 30 min | **This Mac** |
| Due-date rule | Only once due | Shared |
| Monitor all lists | **On** | Shared |
| Monitored lists | (used when "all" is off; turning "all" off starts with every list ticked) | Shared — stored as `{listTitle, accountTitle}` because `calendarIdentifier` can differ between Macs |
| Generic tags | `@mac`, `@computer` | Shared |
| Look for tags in Notes | Off | Shared (Title always on) |
| Mac registry + aliases | auto | Shared |

### 3.1 iCloud sync

`NSUbiquitousKeyValueStore` (entitlement `com.apple.developer.ubiquity-kvstore-identifier`).

- Key `settings.v1` → JSON of all shared settings.
- Key `mac.<macID>` → JSON `{id, name, model, aliases[], networkName, lastSeen}`.
- Observe `didChangeExternallyNotification`, merge, refresh UI. Last-writer-wins per key is fine.
- Per-Mac data lives in `UserDefaults` (never synced): enabled, cooldown minutes, cooldown table, our-alarm records, activity log (last 50 entries).

---

## 4. User interface

### 4.1 Menu bar

- `NSStatusItem` with a template icon (§5). **Click opens the Settings window**; there is no menu.
- Icon dims when disabled on this Mac or when Reminders access is missing.
- App is `LSUIElement` (no Dock icon).
- **Relaunching the app** (Finder/Spotlight) opens the Settings window (`applicationShouldHandleReopen`).

### 4.2 Settings window

Toolbar-tab window titled per tab (see the mockup). Recommended implementation: `NSWindowController` + `NSTabViewController(tabStyle: .toolbar)`, each tab an `NSHostingController` with a SwiftUI form — reliable to open from a status item in an `LSUIElement` app (SwiftUI's `Settings` scene is awkward to open programmatically). Call `NSApp.activate()` when showing it.

Footer on every tab: "Settings synced with iCloud across your Macs" + **Quit Reminders@mac** button.

| Tab | Contents |
|---|---|
| **General** | This Mac: Enabled, Launch at login (both "This Mac only" pills). When you sit down: Wait after unlocking (popup + "Cancelled if the Mac locks or sleeps again first"), Don't repeat the same reminder for (popup, "This Mac only"). Caption: checks run on unlock, wake, login. Reminders with a due date: radio Only once the due time has passed / Any time, with examples. Caption: undated reminders always count. |
| **Lists** | "Monitor all lists" switch, then lists grouped by account with colour dot + checkbox; "Shared" pill for shared lists, "This Mac only" pill for On My Mac lists. |
| **Tags** | Tags for every Mac (list with remove buttons + add field). Look for tags in: Title (always), Notes (switch). "How matching works on <this Mac>" live examples: generic → Fires, this alias → Fires, other Mac alias → Not here, unknown → Ignored, email → Ignored. |
| **Macs** | One card per registered Mac: icon, name, "This Mac" pill, model · last seen, alias chips (removable), network-name chip (not removable), "+ Add alias", "Forget this Mac" (other Macs only). Conflict warning banner. Caption explaining default alias derivation. |
| **Activity** | "Matching reminders on this Mac" with status per reminder: **Will fire**, **Again in N min** (cooldown), **From HH:MM** (not due yet). **Test now** button = run a check immediately, skipping the delay but respecting cooldown. "Recent" log (time, trigger, delay outcome, number fired). Caption explaining the alarm mechanism. Refreshes on `EKEventStoreChanged`. |

### 4.3 Permissions / first run

- Request `EKEventStore.requestFullAccessToReminders()` on first launch.
- If denied: Settings opens with a banner "Reminders access is needed" and a button to open System Settings › Privacy & Security › Reminders. Menu bar icon dimmed.
- Register this Mac in the KVS registry on first launch.

---

## 5. Icon

**Concept: a Mac with a tick (chosen 28 Nov 2026, option "C" with a green tick).** A generic white iMac-style screen + stand (not Apple's logo) with a bold green tick (#34C759) breaking out past the screen's top-right corner; a clear gap is cut out of the Mac where the tick crosses it.

- **App icon:** on a blue→indigo background. An Icon Composer icon (`RemindersAtMac/Resources/AppIcon.icon`) with two layers — `mac.svg` (translucent glass) and `tick.svg` — so the system applies Liquid Glass and dark/tinted variants; Xcode also builds an `.icns` for older macOS.
- **Menu bar icon:** the Mac as an outline with the tick breaking out, monochrome **template** PDF (18 pt) so it adapts to light/dark menu bars. Dimmed (`appearsDisabled`) when disabled on this Mac or without Reminders access.
- All generated by `scripts/make-icons.swift` (edit the geometry/colours there and re-run; layers also in `Design/Icon/`).

---

## 6. Technical notes

- **Entitlements:** App Sandbox; `com.apple.security.personal-information.calendars` (covers Reminders); iCloud KVS; Hardened Runtime.
- **Info.plist:** `LSUIElement = YES`; `NSRemindersFullAccessUsageDescription` and `NSRemindersUsageDescription` ("Reminders@mac reads reminders tagged @mac and adds a short alarm so they alert you when you sit down at this Mac.").
- **EventKit:** fetch with `predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars:)`. Run on a background actor; one shared `EKEventStore`.
- **Logging:** `os.Logger(subsystem: "com.kabatash.RemindersAtMac", category: …)` for triggers, checks, fires, cleanup.
- **Pure, unit-tested core:** tag tokenising/normalising, match decision, due-date qualification, cooldown, default-alias derivation — no EventKit dependencies, so they're easy to test.

## 7. Out of scope (for now)

- Real Reminders **#tags** — not exposed by EventKit or AppleScript.
- A menu in the menu bar item (click just opens Settings).
- Snooze/complete actions (Reminders' own notification handles those).
- iOS companion app.
