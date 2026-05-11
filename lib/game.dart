import 'dart:math';

import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:voice_game/chest.dart';
import 'package:voice_game/gold_hud.dart';
import 'package:voice_game/maze/bsp_dungeon.dart';
import 'package:voice_game/wall.dart';
import 'package:voice_game/player.dart';

class CollisionWorld extends World with HasCollisionDetection {}

class VoiceGame extends FlameGame<CollisionWorld> with TapCallbacks {
  VoiceGame() : super(world: CollisionWorld());

  late final Player _player;
  late final GoldHud _goldHud;
  final List<Wall> _walls = [];
  final List<Chest> _chests = [];
  List<Vector2> _walkableCenters = [];

  /// BSP leaf chambers in world space (ids like room_0 match tool snapshots).
  List<Map<String, dynamic>> _roomsWorld = [];

  Vector2 _dungeonOrigin = Vector2.zero();
  int _dungeonRows = 0;
  int _dungeonCols = 0;

  int _gold = 0;
  final Random _rng = Random();

  static const int _chestCount = 10;

  /// Inset from world edges; lower = larger dungeon (more grid cells in view).
  static const double _mazePad = 20;

  /// One grid step in world units. Wider than [Player.side] so single-tile
  /// BSP corridors are not tight for movement and pathfinding.
  static const double _mazeCellWorld = 64;

  /// World units per second; lower = looser, smoother lag behind the player.
  static const double _cameraFollowMaxSpeed = 400;

  /// Smooth pursuit via [FollowBehavior]; [snap] jumps the viewfinder to the
  /// player (e.g. after spawn or forced relocate).
  void _configureCameraFollow({required bool snap}) {
    camera.follow(_player, maxSpeed: _cameraFollowMaxSpeed, snap: snap);
  }

  void _addGold(int amount) {
    _gold += amount;
    _goldHud.refresh();
  }

  (int rows, int cols, Vector2 origin) _mazeLayout(Vector2 gameSize) {
    final w = gameSize.x;
    final h = gameSize.y;
    final availW = max(1.0, w - 2 * _mazePad);
    final availH = max(1.0, h - 2 * _mazePad);

    // Prefer as many cells as fit; ceil() often gains +1 row/col vs floor when
    // there is leftover space. Only shrink if we'd stick out by more than a
    // full tile (keeps dungeons a bit larger on awkward sizes).
    var cols = max(12, (availW / _mazeCellWorld).ceil());
    var rows = max(12, (availH / _mazeCellWorld).ceil());
    final cw = _mazeCellWorld;
    while (cols * cw > availW + cw && cols > 12) {
      cols--;
    }
    while (rows * cw > availH + cw && rows > 12) {
      rows--;
    }

    final mazeW = cols * _mazeCellWorld;
    final mazeH = rows * _mazeCellWorld;
    final ox = _mazePad + (availW - mazeW) / 2;
    final oy = _mazePad + (availH - mazeH) / 2;
    return (rows, cols, Vector2(ox, oy));
  }

  void _clearWalls() {
    for (final wall in List<Wall>.from(_walls)) {
      wall.removeFromParent();
    }
    _walls.clear();
  }

  void _rebuildDungeonFromBsp(Vector2 gameSize) {
    final (rows, cols, origin) = _mazeLayout(gameSize);
    _dungeonOrigin = origin.clone();
    _dungeonRows = rows;
    _dungeonCols = cols;

    final gen = generateBspDungeonWithRooms(
      rows: rows,
      cols: cols,
      random: _rng,
    );
    final grid = gen.grid;
    _walkableCenters = walkableCellCenters(grid, _mazeCellWorld, origin);

    _roomsWorld = [
      for (var i = 0; i < gen.leafRooms.length; i++)
        _leafRoomGridToWorld(gen.leafRooms[i], i, origin),
    ];

    _clearWalls();
    final segments = horizontalMergedWallSegments(
      grid: grid,
      cellWorld: _mazeCellWorld,
      origin: origin,
    );
    for (final seg in segments) {
      final wall = Wall(size: seg.size.clone(), position: seg.position.clone());
      _walls.add(wall);
      world.add(wall);
    }
  }

  static bool _chestTooCloseToAny(Rect newRect, List<Rect> placed) {
    for (final o in placed) {
      final expanded = Rect.fromLTRB(
        o.left - 20,
        o.top - 20,
        o.right + 20,
        o.bottom + 20,
      );
      if (expanded.overlaps(newRect)) return true;
    }
    return false;
  }

  /// Each chest sits on a walkable maze cell center; keeps spacing vs others.
  void _placeChestsOnWalkable() {
    final candidates = List<Vector2>.from(_walkableCenters)..shuffle(_rng);
    var i = 0;
    final placedRects = <Rect>[];

    for (final chest in _chests) {
      Vector2? chosen;
      while (i < candidates.length && chosen == null) {
        final c = candidates[i++];
        chest.position.setFrom(c);
        final r = chest.toAbsoluteRect();
        if (_chestTooCloseToAny(r, placedRects)) continue;
        chosen = c;
        placedRects.add(r);
      }
      if (chosen != null) {
        chest.position.setFrom(chosen);
      } else if (candidates.isNotEmpty) {
        chest.position.setFrom(candidates.first);
      }
    }
  }

  void _generateLevel(Vector2 gameSize) {
    if (_chests.length != _chestCount) return;
    _rebuildDungeonFromBsp(gameSize);
    _placeChestsOnWalkable();
  }

  bool _rectOverlapsAnyChest(Rect rect) {
    for (final chest in _chests) {
      if (rect.overlaps(chest.toAbsoluteRect())) return true;
    }
    return false;
  }

  /// Axis-aligned bounds of the player if its anchor center were at [c].
  static Rect _playerBoundsAt(Vector2 c) {
    return Rect.fromCenter(
      center: Offset(c.x, c.y),
      width: Player.side,
      height: Player.side,
    );
  }

  bool _playerCenterOverlapsAnyWall(Vector2 center) {
    final bounds = _playerBoundsAt(center);
    for (final wall in _walls) {
      if (bounds.overlaps(wall.toAbsoluteRect())) return true;
    }
    return false;
  }

  bool _playerSpawnBlocked(Vector2 center) {
    return _playerCenterOverlapsAnyWall(center) ||
        _rectOverlapsAnyChest(_playerBoundsAt(center));
  }

  /// Walkable maze cell that does not overlap walls or chests.
  void _placePlayerAtSafeStart(Vector2 gameSize) {
    final candidates = List<Vector2>.from(_walkableCenters)..shuffle(_rng);
    for (final c in candidates) {
      if (!_playerSpawnBlocked(c)) {
        _player.position.setFrom(c);
        return;
      }
    }
    for (final c in candidates) {
      if (!_playerCenterOverlapsAnyWall(c)) {
        _player.position.setFrom(c);
        return;
      }
    }
    if (_walkableCenters.isNotEmpty) {
      _player.position.setFrom(_walkableCenters.first);
    }
  }

  /// Opens a chest when the player overlaps it and [tapWorld] lies inside its
  /// bounds (same rules as a tap). Returns gold gained, or `null` if nothing
  /// happened.
  int? _tryOpenChest(Vector2 tapWorld) {
    final playerRect = _playerBoundsAt(_player.position);
    for (final chest in List<Chest>.from(_chests)) {
      final chestRect = chest.toAbsoluteRect();
      if (!playerRect.overlaps(chestRect)) continue;
      if (!chestRect.contains(Offset(tapWorld.x, tapWorld.y))) continue;
      final gold = _rng.nextInt(5) + 1;
      _addGold(gold);
      chest.removeFromParent();
      _chests.remove(chest);
      return gold;
    }
    return null;
  }

  bool _playerStuckInvalid() {
    return _playerSpawnBlocked(_player.position);
  }

  /// Current player center in world coordinates (same space as tap targets).
  Vector2 get playerWorldPosition => _player.position.clone();

  /// Player center, remaining chest centers, and wall axis-aligned bounds in
  /// world space (for tools / debugging).
  /// BSP chamber id whose bounds contain the player center, if any
  /// (null if the avatar is in a corridor or on a tile shared between areas).
  String? _roomIdContainingPlayer() {
    final px = _player.position.x;
    final py = _player.position.y;
    for (final r in _roomsWorld) {
      final id = r['id'] as String?;
      final b = r['bounds'] as Map<String, dynamic>?;
      if (id == null || b == null) continue;
      final left = (b['left'] as num).toDouble();
      final top = (b['top'] as num).toDouble();
      final right = (b['right'] as num).toDouble();
      final bottom = (b['bottom'] as num).toDouble();
      if (px >= left && px <= right && py >= top && py <= bottom) {
        return id;
      }
    }
    return null;
  }

  Map<String, dynamic> worldLayoutSnapshot() {
    final ox = _dungeonOrigin.x;
    final oy = _dungeonOrigin.y;
    final dungeonW = _dungeonCols * _mazeCellWorld;
    final dungeonH = _dungeonRows * _mazeCellWorld;
    return {
      'player': {'x': _player.position.x, 'y': _player.position.y},
      'player_room_id': _roomIdContainingPlayer(),
      'dungeon': {
        'origin': {'x': ox, 'y': oy},
        'size': {'width': dungeonW, 'height': dungeonH},
        'grid': {'rows': _dungeonRows, 'cols': _dungeonCols},
        'cell_size_world': _mazeCellWorld,
      },
      'rooms': List<Map<String, dynamic>>.from(_roomsWorld),
      'room_semantics': {
        'definition':
            'Each entry in "rooms" is a BSP chamber (enclosed floor region). '
            'Corridors are walkable tiles between chambers but are not listed '
            'as separate rooms—only leaf chambers appear here.',
        'player_room_id':
            'If set, the player’s center lies inside that chamber’s bounds; '
            'if null, the avatar is likely in a corridor or threshold tile.',
        'navigation_hint':
            'To enter a chamber from speech (e.g. “that room”, “the room on '
            'the left”), call get_player_position, use player_room_id and '
            'room bounds/centers to pick the target id, then move_player to '
            'that room\'s center (or another walkable point inside its bounds).',
      },
      'chests': [
        for (final chest in _chests)
          {'x': chest.position.x, 'y': chest.position.y},
      ],
      'walls': [
        for (final wall in _walls) _wallRectToJson(wall.toAbsoluteRect()),
      ],
    };
  }

  static Map<String, double> _wallRectToJson(Rect r) {
    return {'left': r.left, 'top': r.top, 'right': r.right, 'bottom': r.bottom};
  }

  /// BSP leaf chamber bounds and center in world coordinates.
  Map<String, dynamic> _leafRoomGridToWorld(
    LeafRoomGrid room,
    int index,
    Vector2 origin,
  ) {
    final cw = _mazeCellWorld;
    final left = origin.x + room.x * cw;
    final top = origin.y + room.y * cw;
    final right = origin.x + (room.x + room.w) * cw;
    final bottom = origin.y + (room.y + room.h) * cw;
    final cx = (left + right) / 2;
    final cy = (top + bottom) / 2;
    return {
      'id': 'room_$index',
      'kind': 'chamber',
      'bounds': _wallRectToJson(Rect.fromLTRB(left, top, right, bottom)),
      'center': {'x': cx, 'y': cy},
      'grid_cells': {'x': room.x, 'y': room.y, 'w': room.w, 'h': room.h},
    };
  }

  /// Pathfind to [goalWorld] using the same walls and bounds as tap-to-move.
  void navigatePlayerToWorldGoal(Vector2 goalWorld) {
    final gridBounds = Rect.fromLTWH(
      _dungeonOrigin.x,
      _dungeonOrigin.y,
      _dungeonCols * _mazeCellWorld,
      _dungeonRows * _mazeCellWorld,
    );
    _player.navigateTowardWorldGoal(
      goalWorld,
      wallColliders: _walls,
      gridBounds: gridBounds,
      pathCellSize: _mazeCellWorld,
    );
  }

  /// Interact from the player’s current position — opens a chest if the
  /// player’s bounds overlap that chest.
  Map<String, dynamic> interactAtPlayer() {
    final playerRect = _playerBoundsAt(_player.position);
    for (final chest in List<Chest>.from(_chests)) {
      final chestRect = chest.toAbsoluteRect();
      if (!playerRect.overlaps(chestRect)) continue;
      final gold = _rng.nextInt(5) + 1;
      _addGold(gold);
      chest.removeFromParent();
      _chests.remove(chest);
      return {'ok': true, 'action': 'opened_chest', 'gold': gold};
    }
    return {
      'ok': false,
      'reason': 'no_interaction',
      'hint': 'Stand overlapping a chest, then interact again.',
    };
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    _generateLevel(size);
    if (isLoaded && _playerStuckInvalid()) {
      _placePlayerAtSafeStart(size);
      _configureCameraFollow(snap: true);
    }
  }

  @override
  Future<void> onLoad() async {
    _player = Player();
    _goldHud = GoldHud(getGoldCount: () => _gold);

    await world.add(_player);

    for (var i = 0; i < _chestCount; i++) {
      final chest = Chest();
      _chests.add(chest);
      await world.add(chest);
    }

    _generateLevel(size);
    _placePlayerAtSafeStart(size);
    _configureCameraFollow(snap: true);
    await camera.viewport.add(_goldHud);
  }

  @override
  void onTapDown(TapDownEvent event) {
    final goalWorld = camera.globalToLocal(event.canvasPosition.clone());
    if (_tryOpenChest(goalWorld) != null) return;

    navigatePlayerToWorldGoal(goalWorld);
  }
}

class Game extends StatelessWidget {
  const Game({required this.game, super.key});

  final VoiceGame game;

  @override
  Widget build(BuildContext context) {
    return GameWidget(game: game);
  }
}
