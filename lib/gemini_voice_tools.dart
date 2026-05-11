import 'package:flame/components.dart';
import 'package:gemini_live_repository/gemini_live_repository.dart';
import 'package:voice_game/game.dart';

/// Live API tools + handler wiring for [VoiceGame].
Content voiceGameLiveSystemInstruction() {
  return Content(
    role: 'system',
    parts: [
      TextPart(
        'You pilot an avatar in a top-down BSP dungeon maze in world (pixel) '
        'coordinates. The map is a grid of square cells: floors are walkable, '
        'walls are solid rectangles.\n'
        '\n'
        'WHAT IS A “ROOM” HERE:\n'
        '- Each entry under rooms from get_player_position is a chamber: an '
        'axis-aligned floor region (bounds + center) carved as one BSP leaf. '
        'These are the meaningful spaces players mean when they say “room”, '
        '"that room", "the small room", etc.\n'
        '- Narrow hall tiles connecting chambers are corridors—walkable but '
        'not listed as separate rooms. Walls segment chambers from solid '
        'rock and from each other visually.\n'
        '- You infer “which room” from geometry: compare the player position '
        'to each room bounds (inside / nearest / cardinal direction from '
        'center). Chests sit on walkable cell centers and help landmark '
        'chambers.\n'
        '\n'
        'SPATIAL LANGUAGE:\n'
        '- When the user says “go into that room”, “head north”, “the room '
        'with the chest”, first call get_player_position, identify the target '
        'chamber (by id, relative position, or chest proximity), then call '
        'move_player with the room center x,y (or another clear point inside '
        'that room’s bounds). You may chain move_player as pathfinding '
        'settles.\n'
        '\n'
        'INTERACTIONS:\n'
        '- Chests only open after you move onto them: call move_player until '
        'the avatar overlaps the chest (see positions from '
        'get_player_position). Only then call interact (no arguments) for '
        'gold. Never call interact before overlapping the chest—move first, '
        'then interact. Coordinates match tapping the maze.',
      ),
    ],
  );
}

List<Tool> voiceGameLiveTools() {
  return [
    Tool(
      functionDeclarations: [
        FunctionDeclaration(
          name: 'move_player',
          description:
              'Move the avatar to world x,y along paths around walls. Use room '
              'centers from get_player_position when the user names a chamber '
              '("that room", cardinal directions). Call this first to reach '
              'chests or chambers before using interact.',
          parameters: Schema(
            type: SchemaType.object,
            properties: {
              'x': Schema(
                type: SchemaType.number,
                description: 'Target x in world space.',
              ),
              'y': Schema(
                type: SchemaType.number,
                description: 'Target y in world space.',
              ),
            },
            required: ['x', 'y'],
          ),
        ),
        FunctionDeclaration(
          name: 'get_player_position',
          description:
              'Returns a world snapshot: player center; dungeon grid metadata; '
              'rooms (BSP chambers with id, bounds, center—use these to resolve '
              '"that room" / directions); chest centers; wall segments '
              '(left,top,right,bottom). Call before interpreting spatial '
              'references.',
          parameters: Schema(
            type: SchemaType.object,
            properties: {},
            required: [],
          ),
        ),
        FunctionDeclaration(
          name: 'interact',
          description:
              'Use only after move_player has brought the avatar onto a chest. '
              'Opens a chest if the player currently overlaps it. Returns '
              'whether a chest was opened and how much gold was gained.',
          parameters: Schema(
            type: SchemaType.object,
            properties: {},
            required: [],
          ),
        ),
      ],
    ),
  ];
}

GeminiLiveToolCallHandler voiceGameLiveToolHandler(VoiceGame game) {
  return (calls) {
    final responses = <FunctionResponse>[];
    for (final call in calls) {
      switch (call.name) {
        case 'move_player':
          final args = call.args ?? {};
          final x = (args['x'] as num?)?.toDouble();
          final y = (args['y'] as num?)?.toDouble();
          if (x == null || y == null) {
            responses.add(
              FunctionResponse(
                id: call.id,
                name: call.name,
                response: {'ok': false, 'error': 'missing x or y'},
              ),
            );
          } else {
            game.navigatePlayerToWorldGoal(Vector2(x, y));
            responses.add(
              FunctionResponse(
                id: call.id,
                name: call.name,
                response: {'ok': true},
              ),
            );
          }
        case 'get_player_position':
          responses.add(
            FunctionResponse(
              id: call.id,
              name: call.name,
              response: game.worldLayoutSnapshot(),
            ),
          );
        case 'interact':
          responses.add(
            FunctionResponse(
              id: call.id,
              name: call.name,
              response: game.interactAtPlayer(),
            ),
          );
        default:
          responses.add(
            FunctionResponse(
              id: call.id,
              name: call.name,
              response: {'ok': false, 'error': 'unknown function'},
            ),
          );
      }
    }
    return responses;
  };
}
