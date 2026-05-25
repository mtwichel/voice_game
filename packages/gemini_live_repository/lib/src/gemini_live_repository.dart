import 'dart:async';

import 'package:googleai_dart/googleai_dart.dart';
import 'package:meta/meta.dart';

import 'audio/audio_route_monitor.dart';
import 'audio/mic_capture.dart';
import 'audio/speaker_playback.dart';
import 'gemini_live_log.dart';
import 'gemini_live_session.dart';
import 'gemini_live_tool_handler.dart';
import 'models/gemini_live_status.dart';

/// The default Gemini model used for live conversation (native audio in/out).
///
/// Override via [GeminiLiveRepository] or `--dart-define=GEMINI_LIVE_MODEL=...`
/// if your project uses another Live-capable model id.
const String kDefaultGeminiLiveModel = String.fromEnvironment(
  'GEMINI_LIVE_MODEL',
  defaultValue: 'gemini-3.1-flash-live-preview',
);

/// Repository that manages a Gemini Live audio conversation.
///
/// One repository instance owns at most one active session at a time. Call
/// [start] to begin a conversation, [stop] to end it, and [dispose] when the
/// repository is no longer needed.
class GeminiLiveRepository {
  /// Creates a [GeminiLiveRepository].
  ///
  /// [apiKey] must be a valid Google AI API key. The host app typically
  /// supplies this via `--dart-define=GEMINI_API_KEY=...`.
  GeminiLiveRepository({
    required String apiKey,
    String model = kDefaultGeminiLiveModel,
    List<Tool>? liveTools,
    Content? liveSystemInstruction,
    GeminiLiveToolCallHandler? onToolCalls,
    AudioRouteMonitor? audioRouteMonitor,
  }) : _model = model,
       _audioRouteMonitor = audioRouteMonitor,
       _liveTools = liveTools,
       _liveSystemInstruction = liveSystemInstruction,
       _onToolCalls = onToolCalls,
       _client = GoogleAIClient(
         config: GoogleAIConfig.googleAI(authProvider: ApiKeyProvider(apiKey)),
       );

  /// Test-only constructor that injects fakes for the audio + AI clients.
  @visibleForTesting
  GeminiLiveRepository.forTesting({
    required GoogleAIClient client,
    MicCapture? mic,
    SpeakerPlayback? speaker,
    String model = kDefaultGeminiLiveModel,
    List<Tool>? liveTools,
    Content? liveSystemInstruction,
    GeminiLiveToolCallHandler? onToolCalls,
    AudioRouteMonitor? audioRouteMonitor,
  }) : _client = client,
       _model = model,
       _mic = mic,
       _speaker = speaker,
       _audioRouteMonitor = audioRouteMonitor,
       _liveTools = liveTools,
       _liveSystemInstruction = liveSystemInstruction,
       _onToolCalls = onToolCalls;

  final GoogleAIClient _client;
  final String _model;
  final List<Tool>? _liveTools;
  final Content? _liveSystemInstruction;
  final GeminiLiveToolCallHandler? _onToolCalls;
  final AudioRouteMonitor? _audioRouteMonitor;
  MicCapture? _mic;
  SpeakerPlayback? _speaker;
  GeminiLiveSession? _session;
  StreamSubscription<GeminiLiveStatus>? _sessionStatusSub;

  final StreamController<GeminiLiveStatus> _statusController =
      StreamController<GeminiLiveStatus>.broadcast();

  GeminiLiveStatus _lastStatus = const GeminiLiveIdle();
  bool _disposed = false;

  /// Stream of session lifecycle changes. Always seeded with [GeminiLiveIdle]
  /// for new listeners.
  Stream<GeminiLiveStatus> get status async* {
    yield _lastStatus;
    yield* _statusController.stream;
  }

  /// Whether the repository is mid-conversation.
  bool get isActive => _session != null;

  /// Model id used for Live sessions.
  String get model => _model;

  /// Begins a Gemini Live session and starts streaming mic audio.
  Future<void> start() async {
    if (_disposed) {
      throw StateError('GeminiLiveRepository has been disposed');
    }
    if (_session != null) return;

    final mic = _mic ??= MicCapture();
    final speaker = _speaker ??= SpeakerPlayback();

    final session = GeminiLiveSession(
      client: _client,
      model: _model,
      mic: mic,
      speaker: speaker,
      liveTools: _liveTools,
      liveSystemInstruction: _liveSystemInstruction,
      onToolCalls: _onToolCalls,
      audioRouteMonitor: _audioRouteMonitor,
    );
    _session = session;
    _sessionStatusSub = session.statusStream.listen(_emit);

    try {
      await session.start();
    } catch (error, stackTrace) {
      geminiLiveLog(
        'Repository.start failed (model=$_model)',
        error: error,
        stackTrace: stackTrace,
      );
      _sessionStatusSub?.cancel();
      _sessionStatusSub = null;
      _session = null;
      await session.dispose();
      rethrow;
    }
  }

  /// Stops the active Gemini Live session, if any.
  Future<void> stop() async {
    final session = _session;
    if (session == null) return;
    _session = null;
    await session.stop();
    await _sessionStatusSub?.cancel();
    _sessionStatusSub = null;
    await session.dispose();
    _emit(const GeminiLiveIdle());
  }

  /// Releases all underlying resources. Safe to call even when no session has
  /// ever been started.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _sessionStatusSub?.cancel();
    _sessionStatusSub = null;
    final session = _session;
    _session = null;
    await session?.dispose();
    await _mic?.dispose();
    await _speaker?.dispose();
    _client.close();
    if (!_statusController.isClosed) {
      await _statusController.close();
    }
  }

  void _emit(GeminiLiveStatus status) {
    _lastStatus = status;
    if (!_statusController.isClosed) {
      _statusController.add(status);
    }
  }
}
