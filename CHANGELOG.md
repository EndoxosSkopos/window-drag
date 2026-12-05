# Changelog

## 0.9.0 - parallel drag controls

- General has independent Title-Bar Dragging and Visible Drag Strip controls, both enabled by default after permission.
- Drags starting on an interactive strip are routed exclusively to that strip.
- Includes the tested Chrome narrow title-space rule, not the Teams-only trials. Use the visible strip in Teams.

## 0.8.3 - Chrome narrow title-space trial

- Consider narrow groups only on Chrome, at the right of the focused title band, with no exposed child elements or actions.
- Leave the existing resize margins, tab and button role checks, and other apps unchanged.

## 0.8.2 - private drag diagnostics build

- Keep recent rejected drags separate from the last successful move and distinguish resize margins, skipped gestures, and group outcomes.
- Clear logs and drag counters together. No new input capture, window titles, pointer coordinates, or network requests.
- No change to title-bar admission or movement policy.

## 0.8.1 - menu-bar only

- Keep accessory mode while settings are open so the app does not appear as a running Dock item.
- Closing settings never quits; the app exposes Quit Window Drag only in the status menu.
- No change to dragging, permissions, or login registration.

## 0.8.0 - one window and simpler status

- General, Advanced and Diagnostics now share one resizable window; the menu bar keeps status, open, toggle and quit.
- Closing the window records the mode without toggling it. Explicit strip actions and macOS listener stops have separate messages.
- Switching off the visible strip restores title-bar mode only when the strip had paused it.
- Local installation exits without a keypress after success; failures stay readable.

## 0.7.1 - title-area matching and diagnostics

- Match the same focused window through known passive containers and the direct Accessibility window link when parent traversal is incomplete.
- Copy a bounded diagnostic reason for the last drag without window titles, contents, or input details.
- Preserve native click, tab and button handling, opt-in login, and the default-off strip.

## 0.7.0 — optional invisible title-bar mode

- Move from an empty part of a supported title bar using a mouse-only listener.
- Run as a menu bar app, independent of the installer Terminal.
- Move the visible strip and color to Advanced Settings. Keep Start at Login opt-in.

## 0.6.4 — keep strips correctly layered during a drag

- Preserve non-dragged strips and update their overlap.
- Clip the dragged strip live, using click-through panels only for extra visible parts.
- Keep capture across a fully covered region and recover after a missed release.

## 0.6.3 — strip visibility

- Separate display-edge clipping from ordinary-window overlap filtering.
- Keep overlays below system popups and exclude their own previous frames from clipping.
- Preserve the last supported foreground app’s discovery counters when copying diagnostics.

## 0.6.2 — focused-window fallback

- Restore a focused-window strip if the newer window list cannot match it.
- Record anonymous discovery counts and which path was selected in Copy Diagnostics.

## 0.6.1 — flush top-edge strip

- Move the strip inside the top five points of the window, so it remains usable at the top of the screen.
- Keep existing color preferences, clipping, live drag tracking and menu-bar behavior.

## 0.6.0 — persistent, full-width strips

- Match visible windows to Accessibility objects before offering a strip.
- Clip covered sections and track the dragged window on each successful move.
- Keep the menu bar and strips alive after closing the setup window. Use Quit to stop.

## 0.5.1 — geometry build compatibility

- Import and link Core Graphics explicitly for both the pre-install checks and the app. No behavior or permission changes.

## 0.5.0 — direct install

- Improve window position clamping so the strip stays reachable after an edge or display crossing.
- Run geometry checks before installing. Add an optional locally built drag-to-Applications disk image.
- Drop the sandbox probe from the direct-install package.

## 0.4.0 — Window Drag candidate

- Separate app identity, blue five-point top strip, persisted color and opt-in.
- Permission onboarding, macOS-style controls, separate Settings and local diagnostics.
- Explicit optional login registration; closing the main window quits.
- Standard Applications installation, verified replacement and backup.
- Separate sandbox probe for early App Store feasibility testing.
