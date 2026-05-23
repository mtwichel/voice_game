---
date: 2026-05-23
topic: voice-barge-in-interrupt
---

# Voice barge-in: interrupt Gemini Live while speaking

## What We're Building

Enable **natural voice interruption** during an active Gemini Live session: while the model is talking, the user can start speaking and the model stops, local playback clears, and the conversation returns to listening — without ending the whole session.

The Gemini Live API already supports this via `ActivityHandling.startOfActivityInterrupts` and the server `interrupted` flag. The app is configured for it but **currently blocks barge-in** by streaming **silence** to the API whenever the agent is playing audio (`_muteMicForAgentPlayback` in `gemini_live_repository`).

The feature adds **best-practice, adaptive audio behavior**:

1. **Always send real microphone audio** during model speech so server VAD can detect the user (required for API-driven interrupt).
2. **Adapt realtime input settings by output route** (headphones vs speakers vs unknown) to balance responsiveness and false interrupts from speaker→mic bleed.
3. **Keep existing server interrupt handling** (`interrupted` → `clearQueuedAudio()` → `GeminiLiveListening`).
4. **No new tap-to-interrupt UI** for v1 — voice-only, per product direction.

This is a **repository-layer** change (optional debug logging in the overlay). No game or tool-handler changes.

### Uplink behavior (precise)

Today `_muteMicForAgentPlayback` replaces mic chunks with **zeros** while the model is playing and for a short period after `turnComplete`. That must change as follows:

| Phase | Headphones profile | Speakers / unknown profile |
|-------|-------------------|---------------------------|
| Model actively speaking (`GeminiLiveSpeaking`) | **Real mic PCM** → API | **Real mic PCM** → API |
| After `turnComplete`, before returning to listening | Real mic (or minimal guard ≤200 ms if testing shows bleed) | **Silence uplink OK** for ~450 ms (`_kPostTurnCompleteListeningDelay`) to shed echo tail |
| On server `interrupted: true` | Clear speaker queue immediately; real mic; `GeminiLiveListening` | Same |

**Do not** remove the post-turn echo guard on the speaker profile in v1 — only stop muting uplink **during** model speech, which is what blocks barge-in today.

## Why This Approach

### What “best practice” looks like (Zoom, Gemini iOS, WebRTC voice)

| Technique | Purpose |
|-----------|---------|
| **Full-duplex uplink** | Mic stays live while remote audio plays; server (or client VAD) decides when the user is talking. |
| **Acoustic echo cancellation (AEC)** | OS/WebRTC subtracts playback from mic so speaker output is not classified as user speech. |
| **Route-aware behavior** | Headphones ≈ no echo → aggressive barge-in; open speakers → more conservative VAD / guards. |
| **Server-side interrupt** | API sets `interrupted: true`; client stops playback and accepts new user turn. |

The iPhone Gemini app benefits from **iOS voice-optimized audio sessions** (built-in AEC/AGC). macOS in this Flutter app uses `record` + `flutter_soloud` without an explicit AEC pipeline today — so we compensate with **route profiles + conservative speaker defaults**, and leave **platform AEC** as a follow-up if echo remains bad on speakers.

### Approaches considered

**Full-duplex uplink + fixed VAD (simple)** — Remove mic silence during playback; keep current `_kGeminiLiveRealtimeInput`.  
- Pros: Smallest change; unlocks API barge-in immediately.  
- Cons: Speaker echo may cause false interrupts on Mac; no adaptation for headphones.  
- Best when: Prototyping only.

**Route-aware audio profiles (recommended)** — Detect output route (headphones vs built-in/external speakers); apply a `RealtimeInputConfig` profile and uplink policy per profile; optional short post-turn echo guard on speakers only.  
- Pros: Matches industry pattern; good UX for mixed headphone/speaker use; stays on API-native interrupt path.  
- Cons: Needs macOS (and later iOS) route detection; profiles need tuning in real hardware tests.  
- Best when: Production-quality voice game on desktop + mobile.

**Platform AEC first** — Integrate WebRTC AEC or system voice processing before changing mute behavior.  
- Pros: Best speaker experience; closest to Zoom quality.  
- Cons: Large scope; macOS integration non-trivial; delays shipping barge-in.  
- Best when: Speaker-only use is primary and false interrupts are unacceptable.

**Chosen: Route-aware audio profiles** — Ships barge-in now using the API correctly, adapts like consumer voice apps, and documents AEC as phase 2 if speaker testing still shows bleed.

## Key Decisions

| Decision | Rationale |
|----------|-----------|
| **Voice-only interrupt** | User starts speaking → model stops. No separate “stop talking” button in v1. |
| **Remove silence substitution during model speech** | Required so `startOfActivityInterrupts` can fire; silence uplink is the root cause of no barge-in today. |
| **Adaptive profiles by output route** | Headphones: full duplex + standard/medium VAD. Speakers: full duplex + conservative VAD + keep short post-`turnComplete` echo guard (~450 ms). Unknown: treat as **speakers** (safer). |
| **Keep server `interrupted` handling** | Already clears SoLoud queue and returns to listening; extend only if we add local “optimistic” flush before server ack. |
| **Defer platform AEC to phase 2** | YAGNI until speaker profile testing proves insufficient; document spike for macOS Core Audio / WebRTC. |
| **No game-layer changes** | `GeminiLiveSession` + new `AudioRouteMonitor` (or equivalent) in `gemini_live_repository`. No user-facing route UI in v1. |
| **macOS-first v1** | Ship and tune on macOS; iOS follows same profiles when route API exists; web out of v1 (no route detection, different echo behavior). |

### Profile sketch (tunable in implementation)

**Headphones / wired headset / BT HFP profile**

- Uplink: real PCM always while session active.
- `RealtimeInputConfig`: `ActivityHandling.startOfActivityInterrupts`; automatic VAD with **medium** start sensitivity; ~500–800 ms silence duration.
- Post-turn echo guard: **minimal or none** (playback bleed unlikely).

**Built-in or external speakers**

- Uplink: real PCM always (no silence during `GeminiLiveSpeaking`).
- VAD: **low** start sensitivity (current defaults); ~1000 ms silence; keep `prefixPaddingMs` ~220.
- Post-turn: keep **`_kPostTurnCompleteListeningDelay` (~450 ms)** after `turnComplete` before treating mic as “open” for next turn (reduces echo tail false triggers).
- Optional later: **duck speaker volume** when local RMS suggests user speech (not in v1 unless trivial).

**Unknown route**

- Same as **speakers** profile.

### Route detection (implementation notes for `/plan`)

- **macOS**: Small platform channel or dependency wrapping Core Audio / `AVFoundation` output device change notifications (built-in vs headphones vs Bluetooth).
- **iOS** (when tested): `AVAudioSession` route change notifications; likely already closer to Gemini app behavior.
- **Fallback**: If detection unavailable, use speaker profile + log once.
- **Re-apply on device change**: User plugs/unplugs headphones mid-session → hot-swap profile without tearing down WebSocket.

### Code touchpoints (for `/plan`)

| File | Change |
|------|--------|
| `packages/gemini_live_repository/lib/src/gemini_live_session.dart` | Stop zero-fill during `GeminiLiveSpeaking`; profile-driven `RealtimeInputConfig`; profile-driven post-turn guard |
| `packages/gemini_live_repository/lib/src/audio/audio_route_monitor.dart` (new) | Abstract route: `headphones` / `speakers` / `unknown`; listen for device changes |
| `packages/gemini_live_repository/macos/` (or plugin) | Core Audio output device classification |
| `packages/gemini_live_repository/lib/src/gemini_live_repository.dart` | Wire monitor into session factory if needed |
| `lib/gemini_chat_overlay.dart` | No UX change required |

### Existing code to leverage

- `ActivityHandling.startOfActivityInterrupts` — already in `_kGeminiLiveRealtimeInput`.
- `BidiGenerateContentServerContent.interrupted` — already calls `_speaker.clearQueuedAudio()` and `_emitListening()`.
- `LiveSession.signalActivityStart()` / manual VAD — not needed for v1.

### Risks and mitigations

| Risk | Mitigation |
|------|------------|
| False interrupts from speaker echo | Speaker profile: conservative VAD + post-turn silence guard; unknown → speaker; phase 2 AEC if still noisy |
| Live session config not hot-swappable on route change | Spike whether `RealtimeInputConfig` can update mid-session; if not, reconnect session on plug/unplug (document in plan) |
| Route detection wrong on BT | Default BT to speaker profile unless device reports headset/HFP |

### Manual test plan

1. **Headphones**: Start session → trigger long model reply → say “stop” mid-speech → playback stops, status listening, next command works.
2. **Mac speakers**: Same; confirm barge-in works when speaking clearly; note any echo false triggers.
3. **Hot-plug**: Mid-session, plug headphones → barge-in should feel more responsive without restart (or document reconnect if API limits).
4. **Regression**: Tool calls during normal turn (`move_player`) still work; mic FAB end session still works.

### Success criteria

- While model is speaking, user says a short phrase (“stop”, “wait”, “go north”) → model audio stops within **~500 ms–1 s** perceived latency; status returns to listening; next command is understood.
- With **headphones**, barge-in feels responsive; few missed interrupts.
- With **Mac speakers**, barge-in works when user speaks clearly; occasional false interrupt from echo is acceptable for v1 or addressed in phase 2 AEC.
- Ending session via mic FAB still works; no regression in tool calls (`move_player`, etc.).

## Open Questions

- **macOS route API**: Platform channel vs existing Flutter plugin — resolve in planning spike (~1–2 hours).
- **Live config hot-swap**: Can `RealtimeInputConfig` change on an open WebSocket, or must the session reconnect on headphone plug/unplug?
- **Bluetooth classification**: Use Core Audio device type when available; else treat as speakers.

## Out of scope (v1)

- Tap/button “stop speaking”
- Manual VAD / push-to-talk
- Web platform
- Optimistic local interrupt (flush playback before server `interrupted`)
- Full WebRTC AEC integration
- Settings override (“always headphones”)
