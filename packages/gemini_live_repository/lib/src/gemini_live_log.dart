import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show debugPrint;

/// Console / DevTools logging for connection and media failures.
///
/// Never log secrets (API keys, tokens).
const String geminiLiveLogName = 'gemini_live_repository';

void geminiLiveLog(String message, {Object? error, StackTrace? stackTrace}) {
  developer.log(
    message,
    name: geminiLiveLogName,
    error: error,
    stackTrace: stackTrace,
  );

  final prefix = '[$geminiLiveLogName]';
  final buffer = StringBuffer('$prefix $message');
  if (error != null) {
    buffer.writeln('$prefix error: $error');
  }
  if (stackTrace != null) {
    buffer.writeln('$prefix stack trace:\n$stackTrace');
  }
  debugPrint(buffer.toString(), wrapWidth: 1024);
}
