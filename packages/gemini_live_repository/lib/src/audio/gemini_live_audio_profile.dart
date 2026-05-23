import 'package:googleai_dart/googleai_dart.dart';

import 'audio_output_route.dart';

/// Tunable Live audio behavior for a listening setup (headphones vs speakers).
class GeminiLiveAudioProfile {
  const GeminiLiveAudioProfile({
    required this.postTurnEchoGuard,
    required this.realtimeInputConfig,
    this.useSilenceDuringPostTurnGuard = true,
  });

  /// How long after [turnComplete] to keep the post-turn echo guard active.
  final Duration postTurnEchoGuard;

  /// When true, uplink sends silence while the post-turn guard is active.
  final bool useSilenceDuringPostTurnGuard;

  /// VAD / interruption config sent at Live session connect.
  final RealtimeInputConfig realtimeInputConfig;

  /// Conservative defaults for built-in / external speakers and unknown routes.
  static final GeminiLiveAudioProfile speakers = GeminiLiveAudioProfile(
    postTurnEchoGuard: const Duration(milliseconds: 450),
    realtimeInputConfig: _kSpeakersRealtimeInput,
  );

  /// Headphones / headset: minimal echo guard, same interrupt-friendly VAD for v1.
  static final GeminiLiveAudioProfile headphones = GeminiLiveAudioProfile(
    postTurnEchoGuard: Duration.zero,
    useSilenceDuringPostTurnGuard: false,
    realtimeInputConfig: _kSpeakersRealtimeInput,
  );

  static GeminiLiveAudioProfile forRoute(AudioOutputRoute route) {
    return switch (route) {
      AudioOutputRoute.headphones => headphones,
      AudioOutputRoute.speakers || AudioOutputRoute.unknown => speakers,
    };
  }
}

/// Shared VAD tuned for Live audio (see [GeminiLiveSession] docs).
final RealtimeInputConfig _kSpeakersRealtimeInput = RealtimeInputConfig(
  automaticActivityDetection: AutomaticActivityDetection.enabled(
    silenceDurationMs: 1000,
    prefixPaddingMs: 220,
    startSensitivity: StartSensitivity.low,
    endSensitivity: EndSensitivity.low,
  ),
  activityHandling: ActivityHandling.startOfActivityInterrupts,
);
