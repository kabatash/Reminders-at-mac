# Reminders@mac — Build plan

Read `DESIGN.md` first. UI mockup: https://claude.ai/artifact/1tYoKkvFoPUAXQCaevNrLL

Work happens on the Mac in a local Claude Code session (`claude remote-control` or the Claude desktop app) in `~/Developer/Reminders@Mac`.

---

## Phase 0 — Project setup

1. **Copy the Paper Diary layout.** Inspect the earlier Paper Diary project (under `~/Developer` and/or `~/Claude`) and record how it was set up:
   - where the source/Xcode project lives (`~/Developer/...`),
   - what was synced back to `~/Claude/...` and how (script, symlink, build phase, git hook?),
   - where build output / DerivedData goes (must **not** be in the cloud-synced `~/Claude` folder),
   - whether it used an Xcode template or XcodeGen.

   Recreate the same layout for `~/Developer/Reminders@Mac`. Note: the folder name contains `@` — quote paths in scripts.
2. Create the Xcode project (macOS App, Swift, SwiftUI lifecycle with an `NSApplicationDelegateAdaptor`), product name `RemindersAtMac`, display name `Reminders@mac`, bundle ID `com.kabatash.RemindersAtMac`, deployment target macOS 14.
3. Signing: select the developer team. Add capabilities: App Sandbox (+ Calendars), iCloud → Key-value storage, Hardened Runtime.
4. Info.plist keys: `LSUIElement`, Reminders usage descriptions (DESIGN §6).
5. `git init`, `.gitignore` (Xcode, DerivedData, `.DS_Store`, `xcuserdata`), add `DESIGN.md` / `PLAN.md`, push to `kabatash/reminders-at-mac`.
6. Targets: `RemindersAtMac` (app) and `RemindersAtMacTests` (unit tests).

**Done when:** an empty menu bar app builds, runs, and shows a status item.

✅ Done 28 Nov 2026.

## Phase 1 — Spike: prove the fire mechanism ⚠️ decision gate

A throwaway "Fire test" button that, for a hand-picked reminder:

1. Requests full Reminders access.
2. Adds `EKAlarm(absoluteDate: now + 15 s)` and saves.
3. Removes that alarm 2 min later.

Check by hand and write down the results:

- [ ] Fires on the Mac for an **undated** reminder.
- [ ] Fires on the Mac for a reminder **with a due date**.
- [ ] Reaches the iPhone/Watch (and how late). Try 15 s, 30 s, 60 s lead times.
- [ ] Unforgotten (Mac/iPhone) picks it up.
- [ ] Does Reminders show a date on an undated reminder while the alarm exists? Is the reminder left exactly as it was after removal?

**Result (28 Nov 2026):** ✅ fires for undated, date-only and dated reminders; Unforgotten → Watch on time; reminder unchanged after cleanup. Mac banner is Notification-Centre-only for overdue reminders whose own alert is outstanding — accepted (see DESIGN §1.3). Mechanism agreed with Rob: plain temporary alarm, no fallback.

If undated reminders don't fire, implement the **fallback** (temporary due date, restored at cleanup — DESIGN §1.3) and re-test. **Agree the mechanism with the user before Phase 2.**

## Phase 2 — Core engine (pure logic + tests first)

Files (suggested): `Core/TagParser.swift`, `Core/Matcher.swift`, `Core/DueRule.swift`, `Core/Cooldown.swift`, `Core/AliasDeriver.swift`.

- Tokeniser + normaliser (DESIGN §2.1–2.2).
- Match decision: generic / this Mac / nothing (§2.3).
- Due-date rule for both modes, incl. date-only reminders (§1.2).
- Cooldown table (per Mac).
- Default alias from computer name; network-name alias.
- **Unit tests** for all of the above, including: `anna@example.com`, `@mac.`, `@MacBook-Pro` vs `@macbookpro`, `Rob's MacBook Pro`, curly apostrophe `’`, names without a possessive, two tags in one title, tag in notes with notes off/on.

Then the runtime pieces:

- `TriggerMonitor` — unlock / wake / session-active / launch, lock / sleep / resign; coalesce within 10 s; delay with cancel.
- `ReminderService` (actor) — fetch incomplete reminders from monitored lists; apply qualification; fire; record; cleanup timer + launch sweep.
- `ActivityLog` — last 50 entries in UserDefaults.

**Done when:** with lists hard-coded, unlocking fires correctly tagged reminders and the alarm is cleaned up.

✅ Done 28 Nov 2026 — 35 unit tests pass; launch check fired 4 tagged reminders (Mac banners + Unforgotten). Unlock trigger still to confirm by hand.

## Phase 3 — Settings & iCloud sync

- `SettingsStore` (`@Observable`): shared settings in `NSUbiquitousKeyValueStore` (`settings.v1`), per-Mac settings in `UserDefaults` (DESIGN §3).
- `MacRegistry`: Mac ID (IOPlatformUUID → hash, fallback UUID), self-registration, `mac.<id>` records, alias edits, forget, conflict detection, hourly `lastSeen`.
- Lists stored as `{listTitle, accountTitle}`; resolve to `EKCalendar` on each Mac.
- Handle `didChangeExternallyNotification`.

**Done when:** changing a shared setting on Mac A shows up on Mac B; cooldown/enabled stay per-Mac.

🟡 Built 28 Nov 2026 — 49 unit tests pass (incl. two-Mac sync against an in-memory store). Real two-Mac iCloud check pending (needs the MacBook running a build).

## Phase 4 — UI

Match the mockup tab by tab.

- `StatusItemController`: template icon, click → show Settings; dimmed state.
- `SettingsWindowController`: `NSTabViewController(tabStyle: .toolbar)` with General / Lists / Tags / Macs / Activity (SwiftUI views in `NSHostingController`s), footer with sync note + Quit.
- `applicationShouldHandleReopen` → show Settings.
- First-run / no-access banner with a button to open System Settings.
- Launch at login via `SMAppService.mainApp`.
- Activity tab: live list (refresh on `EKEventStoreChanged`), Test now, recent log.

**Done when:** every control in the mockup works and persists.

✅ Done 28 Nov 2026 — native toolbar-tab window matching the mockup; Launch at login (default on); access banner; `scripts/build.sh run` passes `-skipLaunchCheck YES` so dev relaunches don't fire reminders; `open --args -initialTab N` opens a given tab. Not done: "Shared" pill on lists (EventKit doesn't say whether a Reminders list is shared).

## Phase 5 — Icon

- Draw the **@ + checkbox** concept (DESIGN §5) as SVG layers: background squircle gradient (blue → indigo), white `@` ring, checkbox + orange tick.
- Build the app icon in **Icon Composer**; check the light, dark and tinted variants.
- Menu bar template icon (18 pt PDF/SVG, Template rendering) + dimmed state.

✅ Done 28 Nov 2026 — concept changed to a Mac with a green tick breaking out (DESIGN §5); generated by `scripts/make-icons.swift`.

## Phase 6 — Hardening

- Edge cases: reminder completed/deleted between check and fire; list renamed; account offline; Reminders access revoked while running; clock/timezone change; many matching reminders (cap per check, e.g. 10, and log the rest).
- Make sure cleanup never removes an alarm that isn't ours (match date ±1 s and our record).
- Logging review; no crashes when iCloud is signed out (fall back to local-only settings).

✅ Done 28 Nov 2026:
- Completed/deleted between check and fire → skipped quietly (not reported as a failure).
- List renamed → each Mac remembers list IDs and follows the rename in the shared choice; a deleted list is kept in case it returns.
- Reminders access revoked → checks and cleanup pause; alarm records are kept and cleaned once access is back.
- Clock/time zone → cooldown never exceeds its window, cleanup runs at once if the clock went back, statuses refresh on clock/zone/day change.
- Cap of 10 per check with the rest noted in Activity; cleanup only removes our alarm (date ±1 s + record) and accepts Reminders having removed it.
- iCloud signed out → KVS keeps working locally. Logs keep titles private.

## Phase 7 — Test checklist (real devices)

- [ ] Unlock with delay 0 / 3 min; lock before delay elapses → cancelled.
- [ ] Wake from sleep; login; fast user switch.
- [ ] Cooldown 30 min: re-unlock at 5 min (no fire), at 31 min (fires).
- [ ] `@mac` fires on both Macs; `@macbookpro` fires only on the MacBook Pro; `@studio` doesn't fire on the MacBook Pro; `@home` never fires.
- [ ] Due rule: `@mac` due 22:00 — "Only once due" doesn't fire at 21:00 but fires on unlock at 22:30; "Any time" fires at 21:00.
- [ ] Notes toggle on/off.
- [ ] Unmonitored list ignored; "All lists" includes a newly created list.
- [ ] Settings sync between two Macs; aliases editable from either; conflict warning appears.
- [ ] Relaunch opens Settings; menu bar click opens Settings; Quit works; Launch at login survives a reboot.
- [ ] Alarm removed after ~10 min; reminder otherwise unchanged.

## Phase 8 — Distribution

For running on more than one Mac: Product › Archive → **Developer ID** export → notarise (`xcrun notarytool`) → staple. Optionally a simple `scripts/release.sh`. Copy the release build (not build intermediates) to the synced `~/Claude` folder if that's how Paper Diary did it.

✅ Done 28 Nov 2026 — `scripts/release.sh` (Developer ID via Xcode's cloud signing, notarized with the Xcode account, stapled) → `~/Claude/RemindersAtMac/RemindersAtMac-<version>.zip`. 1.0 (build 3) installed in /Applications on the Mac mini; Launch at login follows the installed copy.

---

## Decisions already made

- Fire = add a temporary alarm in Reminders (iPhone will buzz too — accepted).
- Default due rule: **Only once due**. Default cooldown **30 min**, **per Mac**. Default delay 3 min.
- Tags: title always, notes optional; real #tags not supported (API limitation).
- Shared settings via iCloud KVS; per-Mac: enabled, launch at login, cooldown.
- Menu bar click opens Settings (no menu); relaunch opens Settings.
- Icon: a Mac with a green tick breaking out of the screen (was @ + checkbox).
