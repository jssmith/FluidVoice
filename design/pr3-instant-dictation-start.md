# PR 3: Instant Dictation Start

Branch: `instant-dictation-start` (in progress)

## Problem

The first 0.5–1 second of each dictation is silently dropped. The user presses
the hotkey, starts speaking, and the first few words are missing from the
transcription.

The user already disabled the start chime (which helped somewhat), but there
is still a noticeable gap.

## Root cause analysis

### The delay chain

```
keypress
  → startRecording() called on main thread        ~1ms
  → Task { await asr.start() } scheduled          ~1ms
  → asr.start() runs on @MainActor:
      configureSession()    force-init inputNode   ~10ms
      engine.prepare()      allocate buffers       ~50ms
      engine.start()        open CoreAudio HAL     ~200–600ms  ← main culprit
      setupEngineTap()      install tap            ~5ms normally,
                                                   up to 500ms if 0Hz retry fires
  → isRunning = true                               ~1ms
  → 30ms overlay delay
  → overlay appears
```

**The overlay only appears after the engine is fully started.** The user sees
nothing for 200–800ms after pressing the key, starts speaking by reflex, and
loses those words.

### Why engine.start() is so slow

Every recording cycle tears down and fully recreates the `AVAudioEngine` object
(`engineStorage = nil` in `stop()`). On next `start()`, CoreAudio has to
reinitialize the AUHAL AudioUnit from scratch, re-negotiate the audio graph,
and re-open the device. This is the expensive part.

### The usleep problem

`setupEngineTap()` has a 0Hz-format retry loop that uses `usleep(100_000)`
(synchronous, blocks the main thread) up to 5 times. This was added for Intel
Macs post-sleep, but some USB audio interfaces can trigger it on Apple Silicon
too, adding up to 500ms of frozen-main-thread time on top of `engine.start()`.

### Why pre-warming with mic open is not acceptable

Keeping the engine running between recordings keeps the microphone resource
open, which causes the orange recording indicator dot to appear in the macOS
menu bar continuously while FluidVoice is running. This is intrusive and
misleading.

## Solution

### Part 1: Reuse the engine object between recordings

Instead of `engineStorage = nil` in `stop()`, call `engine.stop()` (releases
the mic — orange dot disappears) but **keep the `AVAudioEngine` object alive**.

On next `start()`, since the AVAudioEngine already exists with its AUHAL
AudioUnit configured from the previous session:
- Skip `configureSession()` — inputNode is already instantiated
- Call `startEngine()` directly on the existing engine — `engine.prepare()` is
  faster (AudioUnit already set up), and `engine.start()` skips the full HAL
  negotiation and just re-opens the device

Expected saving: 200–400ms on Apple Silicon.

Device changes and sleep/wake still get a full teardown (existing
`handleDefaultInputChanged` and sleep observer nil `engineStorage` as before).

### Part 2: Show overlay immediately on keypress

Decouple the overlay appearance from `isRunning`. Add a new
`@Published var isPreparingAudio: Bool` to `ASRService`, set to `true` at the
very top of `start()`, cleared just before `isRunning = true` is set.

`MenuBarManager` subscribes to `isPreparingAudio` and triggers `showOverlay`
immediately, before the engine is ready. The user sees the notch appear
instantly on keypress. The waveform starts flat and comes alive once audio is
actually flowing.

This doesn't prevent word droppage by itself, but combined with the engine
reuse it gives the user immediate feedback so they learn when to start speaking.

### Part 3: Replace usleep with async sleep in setupEngineTap

```swift
// Before (blocks main thread):
usleep(retryDelayMs)

// After (yields main actor):
try await Task.sleep(for: .milliseconds(100))
```

`setupEngineTap()` needs to become `async throws` for this. The delay path is
rare (only fires when format is 0Hz), but when it does hit, this keeps the UI
responsive during retries.

### Part 4: Timing instrumentation

Wrap each phase of `start()` with `CFAbsoluteTimeGetCurrent()` timestamps
logged via `DebugLogger`. These appear in Console.app filtered by "ASRService"
and allow measuring the actual improvement on the target machine.

```
[ASRService] start: configureSession 8ms
[ASRService] start: engine.prepare 45ms
[ASRService] start: engine.start 187ms   ← should drop significantly on reuse
[ASRService] start: setupEngineTap 3ms
[ASRService] start: total 243ms
```

## What was considered and rejected

| Approach | Reason rejected |
|----------|----------------|
| Keep engine running (mic always open) | Orange dot always visible — intrusive |
| Move engine.start() off main thread | AVAudioEngine not `Sendable`; unsafe workarounds needed |
| Buffer audio during startup | Complex; reuse approach should eliminate most of the gap |
| Pre-warm on app launch (engine always on) | Same orange dot problem, worse |

## Files to change

| File | Change |
|------|--------|
| `Sources/Fluid/Services/ASRService.swift` | Engine reuse in `stop()`/`stopWithoutTranscription()`, skip `configureSession()` on reuse in `start()`, `isPreparingAudio` published property, timing logs, async `setupEngineTap()` |
| `Sources/Fluid/Services/MenuBarManager.swift` | Subscribe to `isPreparingAudio` to show overlay immediately |

## Testing notes

1. Enable Debug Logging in Preferences. Make two dictations back to back. Check
   Console.app for "start: total" log lines — second should be faster than first.
2. Press hotkey and note how quickly the notch overlay appears. Should be nearly
   instant.
3. Speak immediately on keypress. First word should be captured (verify in
   transcription output).
4. Sleep Mac, wake, dictate. Verify first dictation still works (engine is
   rebuilt after wake).
5. Disconnect and reconnect mic between recordings. Verify engine restarts
   cleanly (existing device-change code path).
