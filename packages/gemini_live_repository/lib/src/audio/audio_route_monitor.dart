import 'audio_output_route.dart';
import 'audio_route_monitor_stub.dart'
    if (dart.library.io) 'audio_route_monitor_io.dart' as route_impl;

/// Observes the system default audio output for route-aware Live profiles.
abstract class AudioRouteMonitor {
  /// Resolves the current output route.
  Future<AudioOutputRoute> get currentRoute;

  /// Releases native listeners, if any.
  Future<void> dispose();

  /// Platform implementation ([AudioOutputRoute.unknown] when unsupported).
  factory AudioRouteMonitor() => route_impl.createAudioRouteMonitor();
}
