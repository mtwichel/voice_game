/// Repository that wires the device microphone and speakers to the
/// Gemini Live API for real-time spoken conversation.
library;

export 'package:googleai_dart/googleai_dart.dart'
    show
        Content,
        FunctionCall,
        FunctionDeclaration,
        FunctionResponse,
        Schema,
        SchemaType,
        TextPart,
        Tool;

export 'src/gemini_live_log.dart';
export 'src/gemini_live_repository.dart';
export 'src/gemini_live_tool_handler.dart';
export 'src/gemini_live_user_messages.dart';
export 'src/models/gemini_live_status.dart';
