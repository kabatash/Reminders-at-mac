# Changelog

## 1.0 — 2026-11-28

First public release.

- Fires reminders tagged `@mac`, `@computer` or a Mac's alias when you unlock, wake, switch back
  to or log in to a matching Mac, by adding a short-lived alarm in Reminders, which is removed about
  10 minutes later.
- Wait after unlocking (cancelled if the Mac locks or sleeps again), a per-Mac "don't repeat"
  window, and a due-date rule.
- Settings and a register of Macs with editable aliases, synced through iCloud (team-signed builds).
- A Settings window with General, Lists, Tags, Macs and Activity tabs, including **Test now**.
- Launch at login; a banner when Reminders access is missing; help moving the app to Applications.
- The core logic is available as Swift packages (`RemindersAtMacCore`, `RemindersAtMacKit`).
