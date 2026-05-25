import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemini_live_repository/src/audio/gemini_live_audio_profile.dart';
import 'package:gemini_live_repository/src/audio/gemini_live_uplink_policy.dart';

void main() {
  group('resolveUplinkSendMode', () {
    test('returns realMic during model speech (no post-turn guard)', () {
      expect(
        resolveUplinkSendMode(
          postTurnEchoGuardActive: false,
          useSilenceDuringPostTurnGuard: true,
        ),
        GeminiLiveUplinkSendMode.realMic,
      );
    });

    test('returns silence when speaker post-turn guard is active', () {
      expect(
        resolveUplinkSendMode(
          postTurnEchoGuardActive: true,
          useSilenceDuringPostTurnGuard: true,
        ),
        GeminiLiveUplinkSendMode.silence,
      );
    });

    test('returns realMic on interrupt path (headphones profile)', () {
      expect(
        resolveUplinkSendMode(
          postTurnEchoGuardActive: true,
          useSilenceDuringPostTurnGuard: false,
        ),
        GeminiLiveUplinkSendMode.realMic,
      );
    });
  });

  group('uplinkPayloadForChunk', () {
    test('silence mode produces zero-filled buffer of same length', () {
      final chunk = Uint8List.fromList([1, 2, 3, 4]);
      final payload = uplinkPayloadForChunk(
        chunk,
        GeminiLiveUplinkSendMode.silence,
      );
      expect(payload.length, chunk.length);
      expect(payload.every((b) => b == 0), isTrue);
    });

    test('realMic mode returns the same buffer reference', () {
      final chunk = Uint8List.fromList([1, 2, 3]);
      final payload = uplinkPayloadForChunk(chunk, GeminiLiveUplinkSendMode.realMic);
      expect(identical(payload, chunk), isTrue);
    });
  });

  group('GeminiLiveAudioProfile', () {
    test('speakers profile uses post-turn echo guard', () {
      expect(
        GeminiLiveAudioProfile.speakers.postTurnEchoGuard,
        const Duration(milliseconds: 450),
      );
      expect(
        GeminiLiveAudioProfile.speakers.useSilenceDuringPostTurnGuard,
        isTrue,
      );
    });

    test('headphones profile skips post-turn silence uplink', () {
      expect(GeminiLiveAudioProfile.headphones.postTurnEchoGuard, Duration.zero);
      expect(
        GeminiLiveAudioProfile.headphones.useSilenceDuringPostTurnGuard,
        isFalse,
      );
    });
  });
}
