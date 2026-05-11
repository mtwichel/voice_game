# Project structure

This repository is a **small Flutter monorepo**: the playable app at the root, a local package for Gemini Live, and a vendored Google AI Dart SDK used only by that package.

```
voice_game/
├── lib/                          # Flutter app (Flame game + Gemini overlay)
├── packages/
│   └── gemini_live_repository/   # Mic → Live API → speaker + tool callbacks
├── third_party/
│   └── googleai_dart/            # Path dependency: Live WebSocket client & models
├── android/  ios/  macos/        # Platform runners (permissions, entitlements)
├── pubspec.yaml                  # Root app: flame + path to gemini_live_repository
└── docs/
    └── project-structure.md      # This file
```

## Root application (`lib/`)

| Path | Role |
|------|------|
| `main.dart` | `MaterialApp` entry; builds one shared `VoiceGame`, wraps it in `GeminiChatOverlay`, passes live tools and handler. |
| `game.dart` | `VoiceGame` — Flame game world: BSP dungeon, walls, chests, player, camera follow, gold HUD; exposes state for tools. |
| `gemini_chat_overlay.dart` | Floating mic UI; lazy `GeminiLiveRepository` with `GEMINI_API_KEY` from `--dart-define`. |
| `gemini_voice_tools.dart` | System instruction text, `Tool` declarations (`move_player`, `get_player_position`, `interact`), and handler that mutates `VoiceGame`. |
| `maze/bsp_dungeon.dart` | BSP dungeon generation and room metadata used for “which room” language. |
| `pathfinding/grid_a_star.dart` | Grid pathfinding for tool-driven movement around walls. |
| `player.dart`, `wall.dart`, `wall_collider.dart`, `chest.dart`, `gold_hud.dart` | Gameplay entities and UI. |

**Runtime flow:** `GeminiChatOverlay` starts audio when the user taps mic. User speech goes to Gemini Live; model responses may include **function calls** that the overlay forwards to `voiceGameLiveToolHandler`, which reads/writes `VoiceGame` (position, interact, snapshot).

## Package: `gemini_live_repository`

Path: `packages/gemini_live_repository/`

Owns everything specific to **real-time voice**: microphone capture (PCM), WebSocket session to Gemini Live, speaker playback, optional tools/system instruction, and status stream for the UI.

Important files:

- `lib/gemini_live_repository.dart` — public export surface.
- `lib/src/gemini_live_repository.dart` — coordinates session lifecycle.
- `lib/src/gemini_live_session.dart` — Live connection details.
- `lib/src/audio/mic_capture.dart`, `lib/src/audio/speaker_playback.dart` — I/O.
- `lib/src/models/gemini_live_status.dart` — idle / connecting / active / error states.

Declared in the root `pubspec.yaml` as:

```yaml
gemini_live_repository:
  path: packages/gemini_live_repository
```

See **`packages/gemini_live_repository/README.md`** for the audio diagram, `--dart-define=GEMINI_API_KEY`, and Live troubleshooting.

## Third party: `googleai_dart`

Path: `third_party/googleai_dart/`

A **path dependency** of `gemini_live_repository` (not published from this repo). It provides the lower-level **Live API** client, message types, and WebSocket plumbing the repository builds on.

If you upgrade or replace this tree, re-run `flutter pub get` from the repo root and fix any API breaks in `gemini_live_repository`.

## Platform folders

Permissions and networking are configured per platform under `android/`, `ios/`, and `macos/` (microphone strings, entitlements, manifests). The package README summarizes what each platform needs; the actual plist / manifest / entitlement edits live in those trees.

## Where to change behavior

- **Game rules / maze / movement** → `lib/game.dart` and related game files.
- **What Gemini can do / system prompt** → `lib/gemini_voice_tools.dart`.
- **Voice session or audio stack** → `packages/gemini_live_repository/lib/`.
- **Live protocol or models** → `third_party/googleai_dart/` (prefer wrapping in the repository package rather than editing third_party from many call sites).
