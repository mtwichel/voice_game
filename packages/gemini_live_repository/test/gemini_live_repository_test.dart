import 'package:flutter_test/flutter_test.dart';
import 'package:gemini_live_repository/gemini_live_repository.dart';

void main() {
  group('GeminiLiveRepository', () {
    test('can be constructed with an API key', () {
      final repository = GeminiLiveRepository(apiKey: 'fake-key');
      expect(repository.isActive, isFalse);
      expect(repository.status, isA<Stream<GeminiLiveStatus>>());
    });

    test('seeds the status stream with Idle', () async {
      final repository = GeminiLiveRepository(apiKey: 'fake-key');
      addTearDown(repository.dispose);

      final first = await repository.status.first;
      expect(first, isA<GeminiLiveIdle>());
    });

    test('dispose is safe before start', () async {
      final repository = GeminiLiveRepository(apiKey: 'fake-key');
      await repository.dispose();
      // Calling dispose twice must not throw.
      await repository.dispose();
    });

    test('stop is a no-op when not running', () async {
      final repository = GeminiLiveRepository(apiKey: 'fake-key');
      addTearDown(repository.dispose);
      await repository.stop();
      expect(repository.isActive, isFalse);
    });
  });

  group('GeminiLiveStatus', () {
    test('errors with the same message are equal', () {
      expect(
        const GeminiLiveError('boom'),
        equals(const GeminiLiveError('boom')),
      );
      expect(
        const GeminiLiveError('boom').hashCode,
        equals(const GeminiLiveError('boom').hashCode),
      );
    });

    test('toString includes meaningful labels', () {
      expect(const GeminiLiveIdle().toString(), 'GeminiLiveIdle');
      expect(const GeminiLiveConnecting().toString(), 'GeminiLiveConnecting');
      expect(const GeminiLiveListening().toString(), 'GeminiLiveListening');
      expect(const GeminiLiveSpeaking().toString(), 'GeminiLiveSpeaking');
      expect(const GeminiLiveError('nope').toString(), 'GeminiLiveError(nope)');
    });
  });
}
