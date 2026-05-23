---
title: "feat: voice barge-in during Gemini Live speech"
type: feat
date: 2026-05-23
---

## feat: voice barge-in during Gemini Live speech - Standard

## Overview

Enable **voice-only barge-in** during an active Gemini Live session: while the model is speaking, the user can talk over it, the server sets `interrupted: true`, local playback clears, and the session returns to **Listening** without ending the mic session.

The API already supports interruption (`ActivityHandling.startOfActivityInterrupts`, server `interrupted` flag). The app blocks it today by **zero-filling mic uplink** during `GeminiLiveSpeaking` (`_muteMicForAgentPlayback` in `gemini_live_session.dart`).

This plan implements **route-aware audio profiles** (headphones vs speakers) on **macOS v1**, sends **real mic PCM during model speech**, and keeps the existing interrupt handler (`clearQueuedAudio` → `GeminiLiveListening`).

**Brainstorm:** [docs/brainstorm/2026-05-23-voice-barge-in-interrupt-brainstorm-doc.md](../brainstorm/2026-05-23-voice-barge-in-interrupt-brainstorm-doc.md)

> **Technical review (2026-05-23):** Single PR approved. Simplify v1: Phase 1 delivers barge-in; defer hot-plug reconnect and per-route VAD differences until QA requires them. Add plugin scaffolding + injectable `AudioRouteMonitor`. See [Technical review notes](#technical-review-notes-2026-05-23).

## Problem Statement / Motivation

Users expect conversational voice UX: they can interrupt the assistant mid-sentence, like Zoom or the Gemini iOS app. The voice game’s Live session feels “deaf” during model playback because uplink silence prevents server VAD from detecting speech.

Without barge-in, users must wait for the model to finish or tap the FAB to end the entire session.

## Proposed Solution

### Architecture (high level)

```mermaid
flowchart LR
  subgraph UI
    FAB[GeminiChatOverlay FAB]
  end
  subgraph gemini_live_repository
    Session[GeminiLiveSession]
    Route[AudioRouteMonitor]
    Profiles[LiveAudioProfile]
    Mic[MicCapture]
    Spk[SpeakerPlayback]
  end
  subgraph API
    Live[Gemini Live WebSocket]
  end
  FAB --> Session
  Route --> Profiles
  Profiles --> Session
  Session --> Mic
  Session --> Spk
  Mic -->|PCM uplink policy| Session
  Session -->|sendAudio| Live
  Live -->|interrupted + audio| Session
```

### Uplink policy (core change)

Replace boolean `_muteMicForAgentPlayback` with explicit **uplink mode** driven by session phase + profile:

| Phase | Headphones profile | Speakers / unknown profile |
|-------|-------------------|---------------------------|
| `GeminiLiveSpeaking` (model audio playing) | `realMic` | `realMic` |
| Post-`turnComplete` echo guard | `realMic` or ≤200 ms silence if QA shows bleed | `silence` for `_kPostTurnCompleteListeningDelay` (~450 ms) |
| `interrupted: true` | `realMic` immediately; cancel echo timer | Same |
| `GeminiLiveListening` | `realMic` | `realMic` |

**Invariant:** Never zero-fill uplink **only because** model audio is playing. Speaker profile may still silence uplink **after** `turnComplete` for echo tail.

### Route-aware profiles

Introduce `LiveAudioProfile` (Dart) with:

- `RealtimeInputConfig` for `LiveConfig` at connect time
- `postTurnEchoGuard` (`Duration.zero` vs `_kPostTurnCompleteListeningDelay`)
- `uplinkDuringPostTurn` (`realMic` vs `silence`)

| Profile | VAD (initial values) | Post-turn guard |
|---------|----------------------|-----------------|
| **headphones** | `StartSensitivity.medium`, silence 600–800 ms, `startOfActivityInterrupts` | None or ≤200 ms |
| **speakers** | Current defaults (`low` / 1000 ms / 220 ms prefix) | 450 ms silence uplink |
| **unknown** | Same as speakers | Same as speakers |

### `AudioRouteMonitor` (macOS v1)

New abstraction in `packages/gemini_live_repository`:

```dart
enum AudioOutputRoute { headphones, speakers, unknown }

abstract class AudioRouteMonitor {
  Stream<AudioOutputRoute> get routeChanges;
  Future<AudioOutputRoute> get currentRoute;
  Future<void> dispose();
}
```

**macOS implementation:** platform channel in `packages/gemini_live_repository/macos/` using Core Audio / `AVFoundation` to classify default output:

- Built-in Mac speaker → `speakers`
- Wired headphones / headset / BT HFP → `headphones`
- BT without headset type → `speakers` (safe default)
- Detection failure → `unknown` → speakers profile

**Stub for non-macOS:** always `unknown` (speakers profile) until iOS is implemented.

### Route change mid-session

`RealtimeInputConfig` is sent in `BidiGenerateContentSetup` at connect only (`live_client.dart` — no update API in SDK).

**Spike (blocking for hot-plug AC):** Confirm whether any client message can update config; if not:

- **Option A (preferred if acceptable):** Client-only uplink policy swap on route change; VAD stays whatever was negotiated at connect until next session.
- **Option B:** Transparent session reconnect on route change (brief `Connecting`, preserve game; use session resumption handle if available).

Document chosen approach in PR description after spike.

### Existing code to keep

```273:277:packages/gemini_live_repository/lib/src/gemini_live_session.dart
        if (interrupted ?? false) {
          _idleAfterAudioTimer?.cancel();
          _muteMicForAgentPlayback = false;
          unawaited(_speaker.clearQueuedAudio());
          _emitListening();
```

Refactor mute flag → uplink mode; **do not** change interrupt side effects.

## Technical Considerations

### Architecture impacts

- All logic stays in `gemini_live_repository`; **no** `lib/game.dart` or `gemini_voice_tools.dart` changes.
- `GeminiChatOverlay` unchanged for v1 (FAB labels already reflect Listening / Speaking).
- Export `AudioOutputRoute` only if needed by tests; keep public API minimal.

### Performance

- Route monitor should debounce device-change notifications (e.g. 300 ms) to avoid reconnect storms.
- No additional allocations on hot mic path beyond current `Uint8List` zero-fill removal.

### Security

- No new secrets; no change to `GEMINI_API_KEY` handling.
- Route logging via existing `geminiLiveLog` only (debug builds).

### Tool calls + interrupt

**v1 policy (explicit):** Game tool side effects are **committed** when `onToolCalls` runs. `BidiGenerateContentToolCallCancellation` remains log-only. Interrupt clears audio and returns to Listening; it does **not** roll back `VoiceGame` state. Document in README if users report confusion.

## Implementation phases

### Phase 0 — Spike (~1–2 hours)

- [ ] Verify Live WebSocket cannot update `realtimeInputConfig` after setup (read `live_session.dart` / send message types).
- [ ] Decide hot-plug strategy (client uplink-only vs reconnect).
- [ ] Pick macOS route API: minimal platform channel vs evaluate `audio_session` / other plugin (prefer smallest dependency that exposes output device class).

### Phase 1 — Uplink fix (enables barge-in; ships first in single PR)

- [ ] Extract pure `GeminiLiveUplinkPolicy` (or `resolveUplinkPayload`) in `packages/gemini_live_repository/lib/src/audio/gemini_live_uplink_policy.dart` with inputs: `isSpeaking`, `postTurnGuardActive`, `interrupted`.
- [ ] Add `GeminiLiveAudioProfile` with **v1 knob**: `postTurnEchoGuard` (`Duration`); keep shared `_kGeminiLiveRealtimeInput` for all routes until Phase 2 tuning.
- [ ] Refactor `gemini_live_session.dart`:
  - [ ] Replace `_muteMicForAgentPlayback` with policy-driven silence (only during post-turn guard, not during Speaking).
  - [ ] During `_playAudioParts` / `GeminiLiveSpeaking`: **never** silence uplink.
  - [ ] On `turnComplete`: start post-turn guard timer (default 450 ms, speakers/unknown).
  - [ ] On `interrupted`: cancel timer, force real mic, existing speaker clear + Listening.
- [ ] Default profile = **speakers** (`postTurnEchoGuard: 450ms`) until monitor lands.
- [ ] Unit tests: policy helper (Speaking → real mic; post-turn + speakers → silence; interrupted → real mic).
- [ ] Inject `AudioRouteMonitor` via `GeminiLiveRepository` / `forTesting` (stub → `unknown` until Phase 2).

### Phase 2 — macOS route monitor (same PR, after Phase 1 tests pass)

- [ ] Add `flutter: plugin:` scaffolding under `packages/gemini_live_repository/macos/` (package is not a plugin today).
- [ ] `lib/src/audio/audio_route_monitor.dart` + macOS implementation; stub for other platforms.
- [ ] **Connect-time only (v1):** `get currentRoute` before `connect()` → set `postTurnEchoGuard` (headphones: 0–200 ms; speakers/unknown: 450 ms).
- [ ] Optional follow-up (not blocking v1 AC): `routeChanges` subscription + debounce; per-route `RealtimeInputConfig` if QA needs it.
- [ ] Phase 0 spike: document that VAD is fixed at connect; no session reconnect in v1.
- [ ] Log on session start: `profile=... route=...`.

### Phase 3 — Tests and docs

- [ ] Extend `packages/gemini_live_repository/test/`:
  - [ ] `gemini_live_uplink_policy_test.dart` — behavioral policy tests (required).
  - [ ] `fake_audio_route_monitor.dart` — for Phase 2 route wiring tests.
  - [ ] Skip profile JSON tests unless profiles are serialized.
- [ ] Update `packages/gemini_live_repository/README.md` — barge-in behavior, macOS headphones tip, known speaker echo limitation.
- [ ] Manual QA matrix (below).

## User flows

### Happy path

1. User taps FAB → Connecting → Listening.
2. User speaks command → model replies with audio → **Speaking**.
3. User speaks over model → server `interrupted` → playback stops → **Listening**.
4. User gives new command → normal turn (tools/audio).

### Edge cases (must not regress)

| Case | Expected |
|------|----------|
| FAB stop during Speaking | Teardown ≤200 ms audible tail; Idle; no leaked SoLoud stream |
| Echo false interrupt (speakers) | Acceptable v1; tune VAD; log `interrupted` |
| Hot-plug headphones mid-session | Profile improves barge-in per spike outcome |
| Interrupt after `move_player` executed | Avatar stays moved; no rollback |
| `turnComplete` then `interrupted` race | Interrupt cancels post-turn timer; Listening wins |
| No API key | Existing snackbar; no session |

```mermaid
sequenceDiagram
  actor User
  participant Session as GeminiLiveSession
  participant API as Gemini Live API
  participant Spk as SpeakerPlayback

  API-->>Session: modelTurn audio
  Session->>Spk: feed
  Session-->>Session: Speaking
  Note over Session: real mic uplink (not zeros)
  User->>Session: speech
  Session->>API: sendAudio(real PCM)
  API-->>Session: interrupted=true
  Session->>Spk: clearQueuedAudio
  Session-->>Session: Listening
```

## Acceptance Criteria

### Functional

- [ ] With **headphones** on macOS: during a long model reply, user says “stop” or a new command → audible playback stops within **1 s**; FAB shows **Listening**; next command is understood without restarting session.
- [ ] With **Mac speakers**: same barge-in works when user speaks clearly over the model.
- [ ] During `GeminiLiveSpeaking`, mic uplink to API is **not** all-zero buffers (verify via log or unit test on policy helper).
- [ ] Speaker profile retains **~450 ms** post-`turnComplete` silence uplink; headphones profile does not use 450 ms silence guard (or ≤200 ms if QA requires).
- [ ] Server `interrupted` still triggers `clearQueuedAudio()` and `GeminiLiveListening`.
- [ ] FAB stop during Speaking ends session to Idle with no continuing playback.
- [ ] Tool calls (`move_player`, `interact`) work on normal turns without requiring session restart.
- [ ] No new UI controls for interrupt (voice only).

### Non-functional

- [ ] `geminiLiveLog` includes active profile and route on session start and route change.
- [ ] macOS route monitor debounced; no crash on plug/unplug.
- [ ] Non-macOS builds compile with stub monitor (speakers profile).

### Out of scope (do not implement)

- Tap-to-interrupt button
- Web platform route detection
- WebRTC / platform AEC
- Optimistic local `clearQueuedAudio` before server ack
- Game state rollback on interrupt
- User settings override

## Success Metrics

- Manual QA passes headphones + speakers barge-in scenarios (see test plan).
- No regression in existing `flutter test` for `gemini_live_repository`.
- Subjective: barge-in feels comparable to Gemini mobile when using headphones on Mac.

## Manual test plan

| # | Setup | Steps | Pass |
|---|--------|-------|------|
| 1 | Headphones | Start session → ask for long reply → say “stop” mid-speech | Playback stops; Listening; new command works |
| 2 | Mac speakers | Same as #1 | Barge-in works when speaking clearly |
| 3 | Speakers | Let model finish turn without interrupt | No spurious immediate re-trigger; returns to Listening |
| 4 | Headphones | Mid-session plug headphones (or reverse) | Profile updates per spike; barge-in still works |
| 5 | Any | “Walk north” during normal turn | Player moves; session stable |
| 6 | Any | FAB stop during Speaking | Idle; silent within ~200 ms |
| 7 | Any | Interrupt during move + long reply | Avatar moved; audio stops; no crash |

## Dependencies & Risks

| Risk | Mitigation |
|------|------------|
| Speaker echo causes false interrupts | Speakers profile + post-turn guard; phase-2 AEC if needed |
| `RealtimeInputConfig` not hot-swappable | Spike; client-only uplink swap or reconnect |
| macOS route API complexity | Time-box spike; fallback unknown → speakers |
| BT misclassified | Default BT to speakers unless headset/HFP |

## References & Research

- Brainstorm: [docs/brainstorm/2026-05-23-voice-barge-in-interrupt-brainstorm-doc.md](../brainstorm/2026-05-23-voice-barge-in-interrupt-brainstorm-doc.md)
- Session uplink mute: `packages/gemini_live_repository/lib/src/gemini_live_session.dart:157-159`, `:375`, `:384-390`
- Interrupt handler: `packages/gemini_live_repository/lib/src/gemini_live_session.dart:273-277`
- Speaker clear: `packages/gemini_live_repository/lib/src/audio/speaker_playback.dart:87`
- Live config at setup only: `third_party/googleai_dart/lib/src/live/live_client.dart` (`BidiGenerateContentSetup`)
- SDK example: `third_party/googleai_dart/example/live_example.dart` (`interrupted`, `startOfActivityInterrupts`)
- [Gemini Live API docs](https://ai.google.dev/gemini-api/docs/live)
- UI overlay: `lib/gemini_chat_overlay.dart` (status-driven FAB only)

## Suggested branch

`feat/voice-barge-in-interrupt`

## Technical review notes (2026-05-23)

### Summary

| Reviewer | Verdict |
|----------|---------|
| Simplicity | Phase 1 is the real fix; avoid over-building route monitor + hot-plug reconnect in v1 |
| VGV | Good layer boundaries; add plugin scaffolding, DI for `AudioRouteMonitor`, behavioral tests |
| PR split | **Single PR** (user choice); logical commit order: Phase 1 → Phase 2 → docs |

### Must address during implementation

1. Extract uplink policy as pure Dart before editing session control flow.
2. Add Flutter plugin metadata before macOS native route code.
3. Inject and dispose `AudioRouteMonitor` in session teardown.
4. Policy tests for Speaking / post-turn / `interrupted` paths.

### Deferred (follow-up issues OK)

- Mid-session hot-plug AC (manual test #4) — acceptable v1: profile applies on next session start.
- Per-route VAD at connect (medium vs low sensitivity) — only if speaker echo QA fails.
- Session reconnect on route change (Option B) — cut from v1.
- Optimistic local `clearQueuedAudio`.
