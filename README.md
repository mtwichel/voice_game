# voice_game

Voice-controlled **Flame** maze game: you play a top-down BSP dungeon on screen, while **Gemini Live** hears you and can move the avatar and open chests using declared tools (mic in, model audio out).

## Prerequisites

- [Flutter](https://docs.flutter.dev/get-started/install) matching this repo’s constraints (see `pubspec.yaml`: Dart `^3.11.5`; the `gemini_live_repository` package expects Flutter `>=3.41.0`).
- A [Google AI Studio](https://aistudio.google.com/) API key with access to the **Gemini Live** models your account supports.

## Quick start

From the repository root:

```bash
flutter pub get
```

Run with your API key passed at compile time (the app reads `GEMINI_API_KEY` via `String.fromEnvironment` — it is not stored in source):

```bash
flutter run --dart-define=GEMINI_API_KEY=your_key_here
```

Pick a device (macOS, iOS, Android, or web). On first voice session the OS or browser will ask for **microphone** permission where applicable.

### Using voice

1. Launch the app — you see the maze and a floating **mic** control.
2. Tap the mic to start a **Gemini Live** session (WebSocket + audio).
3. Speak naturally (e.g. “walk north”, “go to that room”, “open the chest”). The model calls tools such as `get_player_position`, `move_player`, and `interact` wired in `lib/gemini_voice_tools.dart`.
4. Tap the mic again to end the session.

Without `--dart-define=GEMINI_API_KEY=...`, the mic button explains that the key is missing.

### Tests

```bash
flutter test
```

## Project documentation

- **[docs/project-structure.md](docs/project-structure.md)** — how the repo is laid out and how the pieces connect.
- **`packages/gemini_live_repository/README.md`** — audio pipeline, troubleshooting Live WebSocket issues, platform permissions.

## Security note

Never commit real API keys. Prefer `--dart-define` locally, or your IDE’s run configuration, or CI secrets — not checked-in `.env` files with secrets (this project does not require a checked-in env file for keys).
