# Branch Overview

## Active branches

| Branch | Purpose | Status |
|--------|---------|--------|
| `main` | Stable base | Current |
| `feat-enhanced-dictation-hotkey` | Enhanced dictation hotkey + AI override | In progress (pre-existing) |
| `mic-preference-ranking` | PR 1 — microphone preference ranking | Implemented, needs build/test |
| `menu-bar-improvements` | PR 2 — menu bar mic switcher + copy last dictation | Implemented, needs build/test |
| `instant-dictation-start` | PR 3 — eliminate startup delay | Branch created, implementation pending |
| `design-docs` | Design documents only | This branch |

## Branch relationships

```
main
├── feat-enhanced-dictation-hotkey   (off main, pre-existing work)
├── mic-preference-ranking           (off main)
├── menu-bar-improvements            (off main)
├── instant-dictation-start          (off main)
└── design-docs                      (off main, docs only)
```

All feature branches are based directly off `main`. They are independent of
each other and can be built/tested/merged in any order, with one note below.

## Merge order recommendation

**PR 1 before PR 2.** `menu-bar-improvements` has one placeholder where
`selectMicrophone(_:)` only calls `AudioDevice.setDefaultInputDevice` and
updates `preferredInputDeviceUID`. Once `mic-preference-ranking` is merged,
that action should also call
`SettingsStore.shared.promoteMicrophoneToTopOfAvailable(...)` so a menu
quick-switch updates the ranked list. This is a small follow-up edit, not a
blocker.

**PR 3 is fully independent** — it only touches `ASRService` and
`MenuBarManager` in ways that don't overlap with PRs 1 or 2.

**`feat-enhanced-dictation-hotkey`** is independent of PRs 1–3 and can merge
in any order.

## What each PR does

### `feat-enhanced-dictation-hotkey`
Pre-existing work. Adds a second hotkey for "enhanced dictation" (dictation
with AI processing forced on), an AI-override flag, and a locked AI-selection
state shown in the overlay/bottom bar. Also adds `ignoreEnabledSetting` param
to `DictationAIPostProcessingGate.isConfigured()`.

### `mic-preference-ranking` (PR 1)
Replaces the single `preferredInputDeviceUID` setting with an ordered
`[MicrophoneRankEntry]` list. The app always records with the highest-ranked
microphone that is currently connected, regardless of which output device
(headphones, speakers) is active. Includes a drag-to-reorder UI in Preferences
and active-mic display in the notch overlay and menu bar.
See `design/pr1-microphone-preference-ranking.md` for full details.

### `menu-bar-improvements` (PR 2)
Adds two items to the menu bar dropdown: a "Microphone ▶" submenu for instant
mic switching, and "Copy Last Dictation" to recover a transcription that landed
in the wrong place. The menu is rebuilt dynamically via `NSMenuDelegate` each
time it opens.
See `design/pr2-menu-bar-improvements.md` for full details.

### `instant-dictation-start` (PR 3)
Eliminates the ~0.5–1s gap between pressing the hotkey and the microphone
actually capturing audio. Root cause: `AVAudioEngine` is fully destroyed and
recreated on every recording cycle. Fix: keep the engine object alive between
recordings (mic is still released between sessions — no persistent orange dot),
show the overlay immediately on keypress, and replace the blocking `usleep`
retry in `setupEngineTap()` with an async sleep.
See `design/pr3-instant-dictation-start.md` for full details.
