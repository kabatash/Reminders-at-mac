# Testing

## Unit tests

```sh
swift test            # or: scripts/build.sh test
```

They cover the core logic: tag parsing and matching, the due-date rule (including date-only reminders
and time zones), cooldown, alias derivation, the Mac registry and conflicts, settings sync between two
simulated Macs, list rename handling, and clock edge cases.

## Manual checklist (real devices)

Use two Macs signed in to the same iCloud account, ideally with Unforgotten or an iPhone/Watch.

- [ ] Unlock with "Wait after unlocking" set to Immediately, then to 3 min; lock again before 3 min,
      and Activity shows *cancelled*.
- [ ] Wake from sleep (wait for the unlock), log in, and fast user switch.
- [ ] "Don't repeat" 30 min: unlock again at 5 min (no fire), then at 31 min (fires).
- [ ] `@mac` fires on both Macs; a Mac's alias fires only on that Mac; another Mac's alias shows
      *Not here*; `@home` never fires.
- [ ] Due rule: `@mac` due 22:00. *Only once due* doesn't fire at 21:00 but fires on unlock at 22:30;
      *Any time* fires at 21:00.
- [ ] Notes toggle off/on, with the tag only in the notes.
- [ ] An unmonitored list is ignored; "Monitor all lists" includes a newly created list; renaming a
      monitored list keeps it monitored.
- [ ] Settings sync between the Macs; aliases can be edited from either; the conflict warning appears.
- [ ] Reopening the app shows Settings; the menu bar click shows Settings; Quit works; Launch at login
      survives a restart.
- [ ] The temporary alarm is removed after about 10 minutes, and the reminder is otherwise unchanged.
- [ ] Opening the app from Downloads offers *Show in Finder*.

If something doesn't alert, see [DESIGN.md › Diagnosing](DESIGN.md#diagnosing-it-didnt-alert).
