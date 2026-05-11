import 'package:flutter/material.dart';
import 'package:gemini_live_repository/gemini_live_repository.dart';

const String _kGeminiApiKey = String.fromEnvironment('GEMINI_API_KEY');

/// Overlays a small floating mic toggle on top of [child]. Tapping the toggle
/// opens or closes a Gemini Live conversation.
///
/// The repository is lazy: the WebSocket and audio devices are only created
/// after the user actively starts a session, so the game keeps running cleanly
/// when the user has no interest in talking to Gemini.
class GeminiChatOverlay extends StatefulWidget {
  const GeminiChatOverlay({
    required this.child,
    this.liveTools,
    this.liveSystemInstruction,
    this.onToolCalls,
    super.key,
  });

  final Widget child;
  final List<Tool>? liveTools;
  final Content? liveSystemInstruction;
  final GeminiLiveToolCallHandler? onToolCalls;

  @override
  State<GeminiChatOverlay> createState() => _GeminiChatOverlayState();
}

class _GeminiChatOverlayState extends State<GeminiChatOverlay> {
  GeminiLiveRepository? _repository;
  GeminiLiveStatus _status = const GeminiLiveIdle();
  bool _toggling = false;

  bool get _hasApiKey => _kGeminiApiKey.isNotEmpty;

  @override
  void dispose() {
    final repository = _repository;
    if (repository != null) {
      repository.dispose();
    }
    super.dispose();
  }

  GeminiLiveRepository _ensureRepository() {
    final existing = _repository;
    if (existing != null) return existing;

    final repository = GeminiLiveRepository(
      apiKey: _kGeminiApiKey,
      liveTools: widget.liveTools,
      liveSystemInstruction: widget.liveSystemInstruction,
      onToolCalls: widget.onToolCalls,
    );
    repository.status.listen((status) {
      if (!mounted) return;
      setState(() => _status = status);
    });
    _repository = repository;
    return repository;
  }

  Future<void> _onPressed() async {
    if (_toggling) return;
    if (!_hasApiKey) {
      _showMissingKeySnack();
      return;
    }

    setState(() => _toggling = true);
    try {
      final repository = _ensureRepository();
      if (_status is GeminiLiveIdle || _status is GeminiLiveError) {
        await repository.start();
      } else {
        await repository.stop();
      }
    } catch (error, stackTrace) {
      final model = _repository?.model ?? kDefaultGeminiLiveModel;
      final message = geminiLiveUserFacingMessage(error, model);
      geminiLiveLog(
        'GeminiChatOverlay: start/stop failed',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _toggling = false);
    }
  }

  void _showMissingKeySnack() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'No GEMINI_API_KEY set. Run with '
          '--dart-define=GEMINI_API_KEY=your_key',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: widget.child),
          Positioned(
            left: 16,
            bottom: 16,
            child: SafeArea(
              child: _MicToggle(
                status: _status,
                busy: _toggling,
                hasApiKey: _hasApiKey,
                onPressed: _onPressed,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MicToggle extends StatelessWidget {
  const _MicToggle({
    required this.status,
    required this.busy,
    required this.hasApiKey,
    required this.onPressed,
  });

  final GeminiLiveStatus status;
  final bool busy;
  final bool hasApiKey;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, background, foreground, label) = _styling(scheme);

    return FloatingActionButton.extended(
      onPressed: onPressed,
      backgroundColor: background,
      foregroundColor: foreground,
      icon: busy
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                color: foreground,
                strokeWidth: 2.4,
              ),
            )
          : Icon(icon),
      label: Text(label),
    );
  }

  (IconData, Color, Color, String) _styling(ColorScheme scheme) {
    if (!hasApiKey) {
      return (
        Icons.key_off,
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
        'No API key',
      );
    }
    return switch (status) {
      GeminiLiveIdle() => (
        Icons.mic_none,
        scheme.primary,
        scheme.onPrimary,
        'Talk to Gemini',
      ),
      GeminiLiveConnecting() => (
        Icons.cloud_sync,
        scheme.tertiary,
        scheme.onTertiary,
        'Connecting...',
      ),
      GeminiLiveListening() => (
        Icons.mic,
        Colors.green.shade600,
        Colors.white,
        'Listening',
      ),
      GeminiLiveSpeaking() => (
        Icons.graphic_eq,
        Colors.blue.shade600,
        Colors.white,
        'Gemini speaking',
      ),
      GeminiLiveError() => (
        Icons.error_outline,
        scheme.error,
        scheme.onError,
        'Tap to retry',
      ),
    };
  }
}
