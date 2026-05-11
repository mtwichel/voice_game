import 'package:googleai_dart/googleai_dart.dart';

/// Handles [FunctionCall]s from a Gemini Live session and returns
/// [FunctionResponse]s for [LiveSession.sendToolResponse].
typedef GeminiLiveToolCallHandler =
    List<FunctionResponse> Function(List<FunctionCall> calls);
