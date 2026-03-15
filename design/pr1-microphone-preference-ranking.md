# PR 1: Microphone Preference Ranking

Branch: `mic-preference-ranking`

## Problem

FluidVoice had a single `preferredInputDeviceUID` setting that stored one preferred
microphone. When devices connected or disconnected, a Bluetooth-only auto-switch
would promote any newly-connected AirPods to the top unconditionally. There was no
way to express a priority order, and no concept of "always prefer my desk mic over
the built-in mic, but never switch based on which headphones I'm wearing."

The user specifically wanted dictation input to be independent of audio output
device — e.g. listening on headphones while dictating with a USB desk mic.

## Design

### Data model

A new `MicrophoneRankEntry` struct (codable, stored as JSON in UserDefaults):

```swift
struct MicrophoneRankEntry: Codable, Identifiable, Equatable {
    let uid: String   // CoreAudio UID — stable across reboots
    var name: String  // Display name cached for when device is disconnected
}
```

Stored as `microphoneRanking: [MicrophoneRankEntry]` — an ordered array where
index 0 is highest priority.

Key design decisions:
- Disconnected devices stay in the list at their rank position. When they
  reconnect they slot back in correctly without user intervention.
- Output device is completely ignored. The ranking is purely for input devices.
- Migration: on first launch, the existing `preferredInputDeviceUID` is seeded
  as a single-entry ranking. Name is populated on next device-list refresh.

### Auto-switching logic (`ASRService.handleDeviceListChanged`)

Replaced the Bluetooth-only auto-promote logic with a clean ranking-based flow:

1. When `kAudioHardwarePropertyDevices` fires, query all connected input devices
2. For each device, call `ensureMicrophoneInRanking(uid:name:)` — appends if new,
   updates name if changed
3. Call `preferredInputDeviceByRanking(from: currentDevices)` — walks the ranking
   and returns the first entry whose UID is in the connected list
4. If the best ranked device differs from the current system default, call
   `AudioDevice.setDefaultInputDevice(uid:)` to switch
5. The existing `handleDefaultInputChanged` listener fires automatically and
   restarts the engine if recording is active — no double-restart

### Preference promotion

When the user explicitly selects a mic (via the picker or menu), call
`promoteMicrophoneToTopOfAvailable(uid:name:availableUIDs:)` which moves the
chosen device to rank 1 among currently-connected devices but does NOT move it
above any disconnected (cached) entries that outrank it.

Example: ranking = `[Desk (offline), AirPods (online), Built-in (online)]`
Promote Built-in → `[Desk (offline), Built-in (online), AirPods (online)]`

### Settings UI (`MicrophoneRankingView`)

A new `List`-based view embedded in the Audio Devices card in Preferences:

- Connected devices shown at full opacity with a colored status dot
- Disconnected devices shown at 55% opacity (greyed out) in their rank position
- Drag-to-reorder via `ForEach.onMove`
- "Active" badge on the current system default input
- Reordering immediately switches the system default to the new top-ranked
  available device

The existing input device picker is kept alongside the ranking view. Changing
the picker promotes that device to the top of available.

### Active microphone display

`ASRService` publishes `activeMicrophoneName: String`, set when `isRunning`
becomes true (reads `AudioDevice.getDefaultInputDevice()?.name`), cleared on
stop.

- **Notch overlay**: mic icon + device name shown below the waveform during
  recording; hidden during AI post-processing phase
- **Menu bar dropdown**: "Mic: [name]" item appears below the status line while
  recording; hidden when idle

## Files changed

| File | Change |
|------|--------|
| `Sources/Fluid/Persistence/SettingsStore.swift` | `MicrophoneRankEntry`, `microphoneRanking`, helper functions, migration |
| `Sources/Fluid/Services/ASRService.swift` | `activeMicrophoneName` published property, ranking-based `handleDeviceListChanged` |
| `Sources/Fluid/Services/MenuBarManager.swift` | Subscription to `activeMicrophoneName`, "Mic:" menu item |
| `Sources/Fluid/Views/NotchContentViews.swift` | `activeMicrophoneName` in `NotchContentState`, display in `NotchExpandedView` |
| `Sources/Fluid/UI/SettingsView.swift` | `MicrophoneRankingView` embedded in Audio Devices card, picker `onChange` promotes |
| `Sources/Fluid/UI/MicrophoneRankingView.swift` | New file — reorderable ranking list |

## Testing notes

1. Connect a USB mic and the built-in mic. Rank USB mic above built-in in
   Preferences. Disconnect USB mic — app should stay on built-in. Reconnect USB
   mic — app should automatically switch back.
2. Listen on AirPods (audio output) while dictating. Confirm the app uses the
   ranked input device, not the AirPods input.
3. Drag to reorder ranking while not recording. Confirm system default switches
   to match new top-ranked available device immediately.
4. Verify the mic name appears in the notch overlay and menu bar while recording.
