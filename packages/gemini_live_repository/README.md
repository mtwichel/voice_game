# gemini_live_repository

A Flutter sub-package for the `voice_game` app that opens a Gemini Live API
WebSocket session and plumbs the device microphone and speakers through it,
giving us a hands-free voice conversation with Gemini.

## Audio pipeline

```
microphone (record)
  -> PCM16 mono 16 kHz
  -> Gemini Live WebSocket (googleai_dart)
  -> PCM16 mono 24 kHz
  -> speakers (flutter_soloud)
```

## Voice barge-in

While the model is speaking, **real microphone audio** is sent to the Live API so
server VAD can interrupt the reply (`ActivityHandling.startOfActivityInterrupts`).
When the server sets `interrupted: true`, queued speaker audio is cleared and the
session returns to listening.

On **macOS**, the default output device is classified at session start:

- **Headphones / headset** — minimal post-turn echo guard.
- **Built-in or external speakers** — conservative VAD plus a short post-turn
  silence uplink (~450 ms) to reduce speaker→mic false triggers.

For best results when using Mac speakers, speak clearly over the model or use
headphones. Platform AEC may be added later if echo remains problematic.

## Usage

```dart
import 'package:gemini_live_repository/gemini_live_repository.dart';

final repository = GeminiLiveRepository(apiKey: 'YOUR_KEY');

repository.status.listen((status) => print('status: $status'));

await repository.start();
// ... user has a conversation ...
await repository.stop();

await repository.dispose();
```

## Running

The host app reads the API key with `String.fromEnvironment('GEMINI_API_KEY')`,
so launch with:

```bash
flutter run --dart-define=GEMINI_API_KEY=your_real_key
```

On web the browser will prompt for microphone access and the page must be
served from `https` or `localhost`.

## Debug logging

Connection and media failures are logged with `dart:developer` under the name
**`gemini_live_repository`**. In a terminal they appear as lines like:

`[gemini_live_repository] …`

In **VS Code / Android Studio**, open **Debug Console** while running the app.
API keys are never logged.

## Troubleshooting

**`WebSocketConnectionClosed` / connection closes as soon as you start**

The server closed the socket before setup finished. Common causes:

1. **Retired or wrong Live model** — override the model on `GeminiLiveRepository`
   if the default is not enabled for your key, for example:
   `gemini-3.1-flash-live-preview`,
   `gemini-2.0-flash-live-preview-04-09`, or
   `gemini-live-2.5-flash-native-audio` (see current [Live API
   docs](https://ai.google.dev/gemini-api/docs/live)).
2. **API key** — use a key from Google AI Studio; ensure **Generative Language
   API** is enabled for the project billing that key belongs to.
3. **Generation config** — native-audio Live sessions expect a config compatible
   with the model (this package uses `textAndAudio` + a prebuilt voice, not
   `audioOnly` alone).

## Platform setup

Platform permission strings and entitlements live in the host app
(`voice_game`):

- iOS / macOS: `NSMicrophoneUsageDescription` in `Info.plist`
- macOS: `com.apple.security.device.audio-input` and
  `com.apple.security.network.client` in the entitlements files
- Android: `RECORD_AUDIO` and `INTERNET` in `AndroidManifest.xml`
- Web: no manifest config required, browser handles the prompt

Microphone prompts:

- **Android / iOS**: this package calls `permission_handler` before opening the
  mic stream (those platforms ship a native `permission_handler` implementation).
- **macOS / Linux**: `permission_handler` has **no** macOS implementation; the
  app must not call it there. This package skips it and relies on `record` plus
  the plist/entitlements above so the system shows the mic dialog when needed.
