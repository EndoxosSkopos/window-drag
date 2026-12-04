# 0.8.1 acceptance

- [ ] Start from Applications and open settings from the menu bar. Confirm no running app icon appears in the Dock in either state. If you previously pinned a Dock shortcut, it can still be removed manually.
- [ ] Close settings; confirm the menu icon and active mode remain. Reopen from the menu. Choose Quit Window Drag and confirm both the icon and dragging stop.
- [ ] Confirm Start at Login remains opt-in and macOS can still end the process at logout.

- [ ] First launch shows setup; no overlay or listener until enabled.
- [ ] In Chrome, click the window first, then start a drag on empty title space beside the tabs. In copied diagnostics check the last title-bar result. Check Chrome tab drag, a title-bar button, Slack, and a resize edge separately.
- [ ] A plain click, double click, modified click and tab drag behave normally.
- [ ] Drag a recognized empty title area while native drag is failing. Check that closing the setup window does not stop it, then quit from the menu and confirm it stops.
- [ ] Enable the visible fallback from Advanced and confirm the title-bar listener pauses. Disable it and confirm title-bar mode resumes if it was previously on. With title mode originally off, the same test must leave it off.
- [ ] Close the settings window while title-bar mode is active. Reopen from the menu and check that the close entry reports the listener running, then check that title-bar mode still works.
- [ ] Confirm switching between General, Advanced and Diagnostics or choosing a strip color does not spawn a second app window.
- [ ] Confirm a successful install exits without waiting for Return and that the app works after closing Terminal.
- [ ] Check Start at Login remains opt-in.

# Acceptance checklist

- [ ] Installer verifies the signature and launches **/Applications/Window Drag.app** without closing or modifying WindowFix.
- [ ] On a fresh setup, the main window says not granted, the strip switch is disabled, and the app doesn’t prompt until asked.
- [ ] Grant access to the installed copy; confirm the banner changes. Quit and reopen; check it again.
- [ ] Default-off strip appears only after opt-in, over the full unobscured width of visible supported windows. Verify blue initially; change color and relaunch to check persistence.
- [ ] Drag a normal window; try clicking without moving. It should not jump. Try tabs, selection, title-bar buttons and click-away outside the strip. Confirm no action happens on an unsupported or full-screen window.
- [ ] Try two apps, then move between displays and Spaces. Check for orphaned strips when focus changes, the window closes, or permissions are revoked.
- [ ] Reproduce the native title-bar failure without restarting; confirm whether the strip moves that same window. Use nudge as an independent control. A healthy-window demo is not enough.
- [ ] Resize the single window to minimum size. Check that all three pages are scrollable and that labels, color presets, buttons and log do not clip in light/dark appearances. Close the main window and confirm the menu bar item remains. Reopen from it. Use Quit Window Drag and confirm all strips and the menu icon disappear.
- [ ] Check Start at Login off initially, enable and verify via macOS, then disable and verify. Leave disabled unless desired. Test sign-out/reopen only on the personal Mac when ready.
- [ ] Confirm copied logs contain no window titles, contents or account paths.
- [ ] Optional: build the disk image and confirm its Applications shortcut correctly targets the main Applications folder. Launch only the installed copy.

- [ ] Grab an inactive window strip without focusing it. Cover part of it with another window; the covered segment must not steal clicks. Check that the dragged strip tracks through the entire drag and ends aligned.
- [ ] Put a normal window flush against the usable top edge of the display. Confirm the strip overlays the window, never requires a gap, and controls below the top five points remain clickable.
- [ ] With three visible windows, drag the back window behind the front one. The moving strip must show only exposed segments; a third unobstructed window must keep its strip. Drag fully behind, continue out the other side, then release and verify the overlays recover.
