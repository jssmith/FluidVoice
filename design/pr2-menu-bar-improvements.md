# PR 2: Menu Bar Improvements

Branch: `menu-bar-improvements`

## Problem

The menu bar dropdown had no quick access to two frequently-needed actions:

1. **Microphone switching** — changing the input device required opening the full
   Preferences window and navigating to the Audio Devices card.
2. **Copy last dictation** — if a transcription didn't land in the right app (e.g.
   focus was on the wrong window), there was no way to retrieve it from the menu
   bar. The user had to open the main window and navigate to History.

## Design

### New menu structure

```
● Ready to Record (⌥)
—
Microphone ▶
  ✓ Desk Microphone
    MacBook Microphone
    AirPods Pro
Copy Last Dictation
—
Enable / Disable AI Processing
—
Open Fluid Voice
Preferences             ⌘,
Check for Updates...
—
Rollback to Previous Version...
—
Quit Fluid Voice        ⌘Q
```

### Microphone quick-switch submenu

A "Microphone" menu item with an arrow submenu listing all currently-connected
input devices. The current system default input device has a checkmark (`.on`
state).

Selecting a device:
- Calls `AudioDevice.setDefaultInputDevice(uid:)` immediately
- Updates `SettingsStore.shared.preferredInputDeviceUID`
- (When merged with PR 1: also promotes the device to top-of-available in the
  ranking via `promoteMicrophoneToTopOfAvailable`)

### Copy Last Dictation

A "Copy Last Dictation" menu item that:
- Reads `TranscriptionHistoryStore.shared.entries.first?.text`
- Writes it to `NSPasteboard.general` (clears first, then sets string)
- Is **disabled** (greyed out) when the history is empty

### Dynamic menu via `NSMenuDelegate`

Both new items need to be fresh every time the menu opens: the device list may
have changed, and the copy item's enabled state depends on history. Implementing
`NSMenuDelegate.menuNeedsUpdate(_:)` rebuilds the submenu items and updates
the copy item's enabled state just before the menu is shown.

`menuNeedsUpdate` is always called on the main thread by AppKit, so
`MainActor.assumeIsolated { }` is used to safely access `@MainActor` state
without an async hop (which would be too late — the menu would already be
displayed).

## Files changed

| File | Change |
|------|--------|
| `Sources/Fluid/Services/MenuBarManager.swift` | `microphoneMenuItem`, `copyLastDictationMenuItem` stored properties; `rebuildMicrophoneSubmenu()`, `updateCopyLastDictationItem()`, `selectMicrophone(_:)`, `copyLastDictation()` methods; `NSMenuDelegate` extension |

## Notes

- This branch is off `main`, not `mic-preference-ranking`. When both are merged,
  `selectMicrophone(_:)` should be updated to also call
  `SettingsStore.shared.promoteMicrophoneToTopOfAvailable(...)` so a menu
  quick-switch also updates the ranking.
- `menuNeedsUpdate` fires for all menus including submenus. The implementation
  only operates on the main menu (`self.menu`); the submenu itself is rebuilt
  inside `rebuildMicrophoneSubmenu()` rather than via a separate delegate.

## Testing notes

1. Open the menu bar dropdown. Verify "Microphone" submenu lists all connected
   input devices with a checkmark on the active one.
2. Select a different device from the submenu. Confirm macOS system default
   switches immediately (verify in System Settings > Sound).
3. Make a dictation. Open menu. Confirm "Copy Last Dictation" is enabled. Click
   it. Paste into a text editor and verify the text is correct.
4. Fresh launch with no history. Confirm "Copy Last Dictation" is greyed out.
5. Connect/disconnect a mic while the menu is closed. Open menu and verify the
   submenu reflects the new device list.
