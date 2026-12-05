# Window Drag

**A small Mac menu bar app for when dragging a window by its title bar stops working.** Drag empty title-bar space or use a thin visible strip. No modifier keys or open Terminal required in everyday use.

Window Drag is a workaround, not a repair to macOS. It targets the symptom where an app still responds and its window can often be resized, but dragging the empty title area doesn't move it. It won’t make every part of every window draggable.

## Install the source preview

You’ll need a Mac with Apple’s Command Line Tools for Xcode. This preview builds on your Mac and is locally signed, not notarized.

1. Download **Window-Drag-0.9.0-source.zip** from this project’s Releases (under Assets, not GitHub’s automatic “Source code” ZIP). Unzip it in Finder.
2. If Window Drag is already running, choose **Quit Window Drag** from its menu bar icon. Quit any other title-bar drag workaround before testing.
3. Double-click **Install Window Drag.command** in Finder. It builds and checks the app, installs it in **Applications**, and opens it. The installer uses Terminal only for setup. You can close Terminal when it’s done.
4. For subsequent launches, open **Window Drag** from **Applications**. You don’t need to run the installer again.

If the Mac is managed and blocks the installer, stop rather than overriding your organization’s controls.

If you cloned the repo instead of downloading the release asset, open Terminal in the source folder and run `bash "./Install Window Drag.command"`.

## Turn it on

1. In **General**, select **Request Accessibility**. In **System Settings → Privacy & Security → Accessibility**, turn on **Window Drag**. Look for **Device Control and Data Access** if your version uses that label.
2. Return to **General** and choose **Check Permission**. Both **Enable Title-Bar Dragging** and **Use Visible Drag Strip** are selected by default in 0.9.0. You can turn either off without changing the other.
3. In a window that supports it, drag empty title-bar space below the strip. To use the visible strip, drag the colored line itself. Don't start on a tab, button, or resize edge.
4. Close settings to keep dragging active. Reopen settings or quit from the menu bar icon. **Start at Login** is optional. The app doesn't add a running icon to the Dock.

## Why there are two drag modes

- **Title-Bar Dragging** moves a window when you drag from empty title-bar space. It feels like ordinary window dragging and does not require a handle. Some apps don't expose enough information to safely identify that empty space.
- **Visible Drag Strip** adds a thin, dedicated handle at the top of the window. It worked across the apps tested, including Microsoft Teams. **Use the visible strip in Teams**: invisible title-bar dragging isn't reliable there.

Both modes are on by default once Accessibility is granted, so you don't have to switch modes between apps. Turn either off independently in **General**. A drag started on the strip is handled by the strip, not by both modes. Compatibility can vary by app and window.

## Advanced and diagnostics

- **General:** Change the strip color or turn either mode off. **Advanced** has manual window movement for one-off adjustments.
- **Diagnostics:** Use **Copy Diagnostics** if dragging stops. The **Title-bar listener** and **Last title-bar result** lines tell you whether the listener was running and what happened on the last eligible attempt. The hover inspector is optional.
- **After an update:** If access says it isn’t granted, quit Window Drag. In macOS Accessibility settings, check that the entry is for the installed **Applications → Window Drag.app**. If needed, remove only the stale Window Drag entry and add the installed copy, then reopen and check again.

## Permission and privacy

Accessibility lets Window Drag identify the affected window and move it. While enabled, it handles left-button mouse events to recognize a drag. It does not hook keyboard events, record window contents, or send diagnostics over the network. To stop it, choose **Quit Window Drag**. To revoke access, switch off Window Drag in macOS Accessibility settings.

## Uninstall

Turn off **Start at Login** if you enabled it, then choose **Quit Window Drag** from the menu bar. Move **Window Drag.app** from **Applications** to Trash and remove its entry in macOS Accessibility settings.

## Report a problem

Open an issue with your macOS version and build, the affected app and version, and whether a Finder window moves normally in the same session. If possible, compare the same affected window with Window Drag off and on. Paste the **Title-bar listener** and **Last title-bar result** lines from **Diagnostics**, after reviewing them. Please don’t include private window titles, screenshots of work, or system-wide logs.

## License

[MIT](LICENSE).
