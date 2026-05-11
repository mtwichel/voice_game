import 'package:meta/meta.dart';

/// Status of the Gemini Live session.
///
/// Surfaced as a stream by [GeminiLiveRepository.status] so the host app can
/// show a UI affordance for the conversation lifecycle.
@immutable
sealed class GeminiLiveStatus {
  const GeminiLiveStatus();
}

/// No active session; not connected to the Live API.
class GeminiLiveIdle extends GeminiLiveStatus {
  const GeminiLiveIdle();

  @override
  String toString() => 'GeminiLiveIdle';
}

/// Acquiring permissions, opening audio devices, and dialing the WebSocket.
class GeminiLiveConnecting extends GeminiLiveStatus {
  const GeminiLiveConnecting();

  @override
  String toString() => 'GeminiLiveConnecting';
}

/// Mic is streaming to Gemini and we are waiting on / hearing the user.
class GeminiLiveListening extends GeminiLiveStatus {
  const GeminiLiveListening();

  @override
  String toString() => 'GeminiLiveListening';
}

/// Gemini is currently sending audio back through the speakers.
class GeminiLiveSpeaking extends GeminiLiveStatus {
  const GeminiLiveSpeaking();

  @override
  String toString() => 'GeminiLiveSpeaking';
}

/// Recoverable or terminal error in the session.
class GeminiLiveError extends GeminiLiveStatus {
  const GeminiLiveError(this.message);

  final String message;

  @override
  bool operator ==(Object other) =>
      other is GeminiLiveError && other.message == message;

  @override
  int get hashCode => message.hashCode;

  @override
  String toString() => 'GeminiLiveError($message)';
}
