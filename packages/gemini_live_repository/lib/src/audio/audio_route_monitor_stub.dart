import 'audio_output_route.dart';
import 'audio_route_monitor.dart';

AudioRouteMonitor createAudioRouteMonitor() => const StubAudioRouteMonitor();

/// Fallback when no platform monitor is linked.
class StubAudioRouteMonitor implements AudioRouteMonitor {
  const StubAudioRouteMonitor();

  @override
  Future<AudioOutputRoute> get currentRoute async => AudioOutputRoute.unknown;

  @override
  Future<void> dispose() async {}
}
