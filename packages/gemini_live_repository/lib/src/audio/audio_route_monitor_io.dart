import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'audio_output_route.dart';
import 'audio_route_monitor.dart';
import 'audio_route_monitor_stub.dart';

const _channel = MethodChannel('dev.voice_game/gemini_live_repository/audio_route');

AudioRouteMonitor createAudioRouteMonitor() {
  if (!kIsWeb && Platform.isMacOS) {
    return const _MacosMethodChannelAudioRouteMonitor();
  }
  return const StubAudioRouteMonitor();
}

class _MacosMethodChannelAudioRouteMonitor implements AudioRouteMonitor {
  const _MacosMethodChannelAudioRouteMonitor();

  @override
  Future<AudioOutputRoute> get currentRoute async {
    try {
      final name = await _channel.invokeMethod<String>('getDefaultOutputRoute');
      return _parseRoute(name);
    } on MissingPluginException {
      return AudioOutputRoute.unknown;
    } on PlatformException {
      return AudioOutputRoute.unknown;
    }
  }

  AudioOutputRoute _parseRoute(String? value) {
    return switch (value) {
      'headphones' => AudioOutputRoute.headphones,
      'speakers' => AudioOutputRoute.speakers,
      _ => AudioOutputRoute.unknown,
    };
  }

  @override
  Future<void> dispose() async {}
}
