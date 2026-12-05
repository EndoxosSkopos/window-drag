# 0.9.0 parallel modes acceptance

- [ ] After granting Accessibility on first launch of 0.9.0, verify both toggles are on and both paths appear active. Start at Login must remain opt-in.
- [ ] Keep both on: drag Teams by its visible strip, then Chrome by an empty part of its title bar below the strip. Neither window should jump or move twice.
- [ ] Turn each toggle off in turn. The other must stay on, and both choices must survive quit and reopening.
- [ ] Confirm tab reordering and tear-out, new tab, Teams search and menu, and corner resizing work outside the strip. Test a second display and an overlapping normal window.
- [ ] Close settings. The menu bar icon and enabled modes remain; Quit from the menu removes the icon and both modes.
- [ ] Revoke Accessibility, and verify both paths stop. If access is granted again, only the selected modes resume.

Use existing geometry self-checks during installation. Native mouse routing and UI layout must be tested on macOS.
