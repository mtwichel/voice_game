import 'package:flutter/material.dart';
import 'package:voice_game/game.dart';
import 'package:voice_game/gemini_chat_overlay.dart';
import 'package:voice_game/gemini_voice_tools.dart';

void main() {
  runApp(const MainApp());
}

class MainApp extends StatefulWidget {
  const MainApp({super.key});

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends State<MainApp> {
  late final VoiceGame _voiceGame = VoiceGame();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: GeminiChatOverlay(
        liveTools: voiceGameLiveTools(),
        liveSystemInstruction: voiceGameLiveSystemInstruction(),
        onToolCalls: voiceGameLiveToolHandler(_voiceGame),
        child: Game(game: _voiceGame),
      ),
    );
  }
}
