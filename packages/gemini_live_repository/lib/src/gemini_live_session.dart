import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:googleai_dart/googleai_dart.dart';
import 'package:meta/meta.dart';
import 'package:web_socket/web_socket.dart';

import 'audio/audio_route_monitor.dart';
import 'audio/gemini_live_audio_profile.dart';
import 'audio/gemini_live_uplink_policy.dart';
import 'audio/mic_capture.dart';
import 'audio/speaker_playback.dart';
import 'gemini_live_log.dart';
import 'gemini_live_tool_handler.dart';
import 'gemini_live_user_messages.dart';
import 'models/gemini_live_status.dart';

/// Orchestrates a single Gemini Live conversation: connects the WebSocket,
/// pumps mic frames into it, plays the model's audio back through the
/// speakers, and surfaces lifecycle changes via [statusStream].
///
/// One session is owned by [GeminiLiveRepository] at a time.
class GeminiLiveSession {
  GeminiLiveSession({
    required GoogleAIClient client,
    required String model,
    required MicCapture mic,
    required SpeakerPlayback speaker,
    AudioRouteMonitor? audioRouteMonitor,
    List<Tool>? liveTools,
    Content? liveSystemInstruction,
    GeminiLiveToolCallHandler? onToolCalls,
  }) : _client = client,
       _model = model,
       _mic = mic,
       _speaker = speaker,
       _audioRouteMonitor = audioRouteMonitor ?? AudioRouteMonitor(),
       _liveTools = liveTools,
       _liveSystemInstruction = liveSystemInstruction,
       _onToolCalls = onToolCalls;

  final GoogleAIClient _client;
  final String _model;
  final MicCapture _mic;
  final SpeakerPlayback _speaker;
  final AudioRouteMonitor _audioRouteMonitor;
  final List<Tool>? _liveTools;
  final Content? _liveSystemInstruction;
  final GeminiLiveToolCallHandler? _onToolCalls;

  final StreamController<GeminiLiveStatus> _statusController =
      StreamController<GeminiLiveStatus>.broadcast();

  LiveClient? _liveClient;
  LiveSession? _liveSession;
  StreamSubscription<BidiGenerateContentServerMessage>? _messagesSubscription;
  StreamSubscription<Uint8List>? _micSubscription;
  Timer? _idleAfterAudioTimer;
  bool _running = false;
  bool _disposed = false;

  /// Whether we already emitted [GeminiLiveSpeaking] for the current reply.
  bool _speakingUiActive = false;

  GeminiLiveAudioProfile _audioProfile = GeminiLiveAudioProfile.speakers;

  /// After [turnComplete], speaker profile may stream silence briefly (echo).
  bool _postTurnEchoGuardActive = false;

  Stream<GeminiLiveStatus> get statusStream => _statusController.stream;

  /// Opens audio devices, dials the WebSocket, and begins streaming.
  ///
  /// Throws if a session is already running or the repository was disposed.
  Future<void> start() async {
    if (_disposed) {
      throw StateError('GeminiLiveSession has been disposed');
    }
    if (_running) {
      throw StateError('GeminiLiveSession is already running');
    }
    _running = true;
    _emit(const GeminiLiveConnecting());

    try {
      geminiLiveLog(
        'Starting session (model=$_model, web=$kIsWeb, '
        'platform=$defaultTargetPlatform)',
      );
      geminiLiveLog('Opening speaker (SoLoud)…');
      await _speaker.start();
      geminiLiveLog('Opening microphone stream…');
      final micStream = await _mic.start();

      final route = await _audioRouteMonitor.currentRoute;
      _audioProfile = GeminiLiveAudioProfile.forRoute(route);
      geminiLiveLog(
        'Audio profile route=$route postTurnEchoGuard='
        '${_audioProfile.postTurnEchoGuard.inMilliseconds}ms',
      );

      geminiLiveLog('Creating Live API client…');
      final liveClient = _client.createLiveClient();
      _liveClient = liveClient;

      geminiLiveLog('Connecting WebSocket / Live session…');
      final session = await liveClient.connect(
        model: _model,
        liveConfig: LiveConfig(
          generationConfig: LiveGenerationConfig.audioOnly(),
          systemInstruction: _liveSystemInstruction,
          tools: _liveTools,
          realtimeInputConfig: _audioProfile.realtimeInputConfig,
        ),
      );
      _liveSession = session;

      geminiLiveLog(
        'WebSocket open; sessionId will be set after setupComplete '
        '(current=${session.sessionId})',
      );

      _messagesSubscription = session.messages.listen(
        _onServerMessage,
        onError: (Object error, StackTrace stackTrace) {
          geminiLiveLog(
            'Live message stream error',
            error: error,
            stackTrace: stackTrace,
          );
          _emit(GeminiLiveError('Live session error: $error'));
        },
        onDone: () {
          geminiLiveLog('Live message stream closed (onDone)');
          if (_running) {
            _running = false;
            _emit(const GeminiLiveIdle());
          }
        },
      );

      _micSubscription = micStream.listen(
        (chunk) {
          final live = _liveSession;
          if (live != null && live.isConnected) {
            try {
              final mode = resolveUplinkSendMode(
                postTurnEchoGuardActive: _postTurnEchoGuardActive,
                useSilenceDuringPostTurnGuard:
                    _audioProfile.useSilenceDuringPostTurnGuard,
              );
              live.sendAudio(uplinkPayloadForChunk(chunk, mode));
            } catch (e, st) {
              geminiLiveLog(
                'sendAudio failed (isConnected=${live.isConnected})',
                error: e,
                stackTrace: st,
              );
            }
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          geminiLiveLog(
            'Microphone stream error',
            error: error,
            stackTrace: stackTrace,
          );
          _emit(GeminiLiveError('Microphone error: $error'));
        },
      );

      _emitListening();
      geminiLiveLog('Session ready; listening for audio / server messages');
    } on LiveSessionClosedException catch (e, st) {
      geminiLiveLog(
        'LiveSessionClosedException code=${e.code} reason=${e.reason}',
        error: e,
        stackTrace: st,
      );
      final detail = StringBuffer('Server closed the WebSocket')
        ..write(e.code != null ? ' (code ${e.code})' : '')
        ..write(e.reason != null && e.reason!.isNotEmpty ? ': ${e.reason}' : '')
        ..write(
          '. Check GEMINI_API_KEY, enable the Generative Language API for that '
          'key, and try a supported Live model id if this persists.',
        );
      _emit(GeminiLiveError(detail.toString()));
      await _teardown();
      rethrow;
    } on WebSocketConnectionClosed catch (e, st) {
      geminiLiveLog(
        'WebSocket closed before setup completed',
        error: e,
        stackTrace: st,
      );
      _emit(
        GeminiLiveError(
          'Connection closed before setup completed ($e). Usually the server '
          'rejected the session: wrong or retired model id, invalid API key, '
          'or Live API not enabled. Try `--dart-define=GEMINI_LIVE_MODEL=...` '
          'or another Live model id (e.g. gemini-2.0-flash-live-preview-04-09).',
        ),
      );
      await _teardown();
      rethrow;
    } on LiveConnectionException catch (e, st) {
      geminiLiveLog(
        'LiveConnectionException uri=${e.uri} message=${e.message}',
        error: e,
        stackTrace: st,
      );
      _emit(GeminiLiveError('Could not connect to Live API: $e'));
      await _teardown();
      rethrow;
    } on LiveSessionSetupException catch (e, st) {
      geminiLiveLog(
        'LiveSessionSetupException details=${e.details}',
        error: e,
        stackTrace: st,
      );
      _emit(GeminiLiveError(messageForLiveSessionSetupFailure(e, _model)));
      await _teardown();
      rethrow;
    } catch (error, stackTrace) {
      geminiLiveLog(
        'Failed to start session',
        error: error,
        stackTrace: stackTrace,
      );
      _emit(GeminiLiveError('Failed to start session: $error'));
      await _teardown();
      rethrow;
    }
  }

  /// Closes the WebSocket and tears down audio devices.
  ///
  /// Safe to call when the session is not running.
  Future<void> stop() async {
    if (!_running) return;
    geminiLiveLog('stop() requested');
    _running = false;
    await _teardown();
    _emit(const GeminiLiveIdle());
  }

  /// Permanently releases all resources owned by this session.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _running = false;
    await _teardown();
    await _statusController.close();
  }

  void _onServerMessage(BidiGenerateContentServerMessage message) {
    switch (message) {
      case BidiGenerateContentSetupComplete(:final sessionId):
        geminiLiveLog('Server setupComplete sessionId=$sessionId');
      case BidiGenerateContentServerContent(
        :final modelTurn,
        :final turnComplete,
        :final interrupted,
      ):
        if (interrupted ?? false) {
          geminiLiveLog('Server interrupted model output');
          _idleAfterAudioTimer?.cancel();
          _postTurnEchoGuardActive = false;
          unawaited(_speaker.clearQueuedAudio());
          _emitListening();
        } else if (modelTurn != null) {
          _playAudioParts(modelTurn);
        }
        if (turnComplete ?? false) {
          _scheduleReturnToListening();
        }
      case BidiGenerateContentToolCall(:final functionCalls):
        _dispatchToolCalls(functionCalls);
      case BidiGenerateContentToolCallCancellation(:final ids):
        geminiLiveLog('Server toolCallCancellation ids=$ids');
      case GoAway(:final timeLeft):
        geminiLiveLog('Server GoAway timeLeft=$timeLeft');
      case SessionResumptionUpdate(:final newHandle, :final resumable):
        geminiLiveLog(
          'SessionResumptionUpdate resumable=$resumable '
          'newHandle=${newHandle != null ? "(present)" : "null"}',
        );
      case UnknownServerMessage(:final rawJson):
        geminiLiveLog('Unknown server message keys=${rawJson.keys.toList()}');
    }
  }

  void _dispatchToolCalls(List<FunctionCall> functionCalls) {
    geminiLiveLog('Tool call batch: ${functionCalls.length} function(s)');
    for (final call in functionCalls) {
      geminiLiveLog(
        'Tool call in: id=${call.id} name=${call.name} '
        'args=${jsonEncode(call.args ?? <String, dynamic>{})}',
      );
    }

    final handler = _onToolCalls;
    final live = _liveSession;
    if (handler == null) {
      geminiLiveLog(
        'Tool call: no onToolCalls handler registered; skipping responses',
      );
      return;
    }
    if (live == null || !live.isConnected) {
      geminiLiveLog(
        'Tool call: session not connected '
        '(live=${live != null}, connected=${live?.isConnected}); '
        'skipping responses',
      );
      return;
    }
    try {
      final responses = handler(functionCalls);
      for (final r in responses) {
        geminiLiveLog(
          'Tool call out: id=${r.id} name=${r.name} '
          'response=${jsonEncode(r.response)}',
        );
      }
      live.sendToolResponse(responses);
    } catch (e, st) {
      geminiLiveLog('onToolCalls failed', error: e, stackTrace: st);
      final errorResponses = <FunctionResponse>[
        for (final call in functionCalls)
          FunctionResponse(
            id: call.id,
            name: call.name,
            response: {'ok': false, 'error': e.toString()},
          ),
      ];
      for (final r in errorResponses) {
        geminiLiveLog(
          'Tool call out (handler error): id=${r.id} name=${r.name} '
          'response=${jsonEncode(r.response)}',
        );
      }
      try {
        live.sendToolResponse(errorResponses);
      } catch (sendError, sendSt) {
        geminiLiveLog(
          'sendToolResponse after handler failure',
          error: sendError,
          stackTrace: sendSt,
        );
      }
    }
  }

  void _playAudioParts(Content modelTurn) {
    var hadAudio = false;
    for (final part in modelTurn.parts) {
      if (part is InlineDataPart) {
        final data = part.inlineData;
        if (data.mimeType.startsWith('audio/')) {
          final bytes = Uint8List.fromList(base64Decode(data.data));
          _speaker.feed(bytes);
          hadAudio = true;
        }
      }
    }
    if (hadAudio) {
      _postTurnEchoGuardActive = false;
      _idleAfterAudioTimer?.cancel();
      if (!_speakingUiActive) {
        _speakingUiActive = true;
        _emit(const GeminiLiveSpeaking());
      }
    }
  }

  void _scheduleReturnToListening() {
    _idleAfterAudioTimer?.cancel();
    final guard = _audioProfile.postTurnEchoGuard;
    if (guard > Duration.zero) {
      _postTurnEchoGuardActive = true;
    }
    _idleAfterAudioTimer = Timer(guard, () {
      if (_running) {
        _emitListening();
      }
    });
  }

  void _emitListening() {
    _speakingUiActive = false;
    _postTurnEchoGuardActive = false;
    _emit(const GeminiLiveListening());
  }

  void _emit(GeminiLiveStatus status) {
    if (_statusController.isClosed) return;
    _statusController.add(status);
  }

  Future<void> _teardown() async {
    _idleAfterAudioTimer?.cancel();
    _idleAfterAudioTimer = null;

    final micSub = _micSubscription;
    _micSubscription = null;
    await micSub?.cancel();

    final session = _liveSession;
    _liveSession = null;
    if (session != null && session.isConnected) {
      try {
        session.signalAudioStreamEnd();
      } catch (e, st) {
        geminiLiveLog(
          'signalAudioStreamEnd during teardown',
          error: e,
          stackTrace: st,
        );
      }
      try {
        await session.close();
      } catch (e, st) {
        geminiLiveLog(
          'session.close during teardown',
          error: e,
          stackTrace: st,
        );
      }
    }

    final messagesSub = _messagesSubscription;
    _messagesSubscription = null;
    await messagesSub?.cancel();

    final liveClient = _liveClient;
    _liveClient = null;
    if (liveClient != null) {
      try {
        await liveClient.close();
      } catch (e, st) {
        geminiLiveLog(
          'liveClient.close during teardown',
          error: e,
          stackTrace: st,
        );
      }
    }

    try {
      await _mic.stop();
    } catch (e, st) {
      geminiLiveLog('mic.stop during teardown', error: e, stackTrace: st);
    }
    try {
      await _speaker.stop();
    } catch (e, st) {
      geminiLiveLog('speaker.stop during teardown', error: e, stackTrace: st);
    }

    try {
      await _audioRouteMonitor.dispose();
    } catch (e, st) {
      geminiLiveLog(
        'audioRouteMonitor.dispose during teardown',
        error: e,
        stackTrace: st,
      );
    }
  }

  @visibleForTesting
  bool get isRunning => _running;
}
