import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:flame/effects.dart';
import 'package:flutter/material.dart';

import 'package:voice_game/pathfinding/grid_a_star.dart';
import 'package:voice_game/wall_collider.dart';

/// Collapse collinear axis-aligned waypoints so long halls are one move (fewer
/// segment boundaries where collision can cancel the [SequenceEffect]).
List<Vector2> simplifyAxisAlignedPath(List<Vector2> path) {
  if (path.length <= 2) return [for (final p in path) p.clone()];
  const eps = 1e-3;
  final out = <Vector2>[path.first.clone()];
  for (var i = 1; i < path.length - 1; i++) {
    final a = out.last;
    final b = path[i];
    final c = path[i + 1];
    final abH = (b.y - a.y).abs() < eps;
    final bcH = (c.y - b.y).abs() < eps;
    final abV = (b.x - a.x).abs() < eps;
    final bcV = (c.x - b.x).abs() < eps;
    if (abH && bcH && (b.x - a.x).sign == (c.x - b.x).sign) {
      continue;
    }
    if (abV && bcV && (b.y - a.y).sign == (c.y - b.y).sign) {
      continue;
    }
    out.add(b.clone());
  }
  out.add(path.last.clone());
  return out;
}

class Player extends RectangleComponent with CollisionCallbacks {
  static const double side = 40;

  /// Hitbox diameter / pathfinding agent size (inset from [side]). Circle body
  /// slides past right-angle corners better than a square hitbox.
  static const double collisionExtent = 30;
  static const double moveSpeed = 420;

  Player()
    : super(
        size: Vector2.all(side),
        paint: Paint()..color = Colors.blue,
        anchor: Anchor.center,
      );

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    add(CircleHitbox(radius: collisionExtent / 2, anchor: Anchor.center));
  }

  /// Stops active tap-driven movement (path following).
  void clearMovement() {
    for (final child in children.toList()) {
      if (child is MoveEffect || child is SequenceEffect) {
        child.removeFromParent();
      }
    }
  }

  /// Plans a path to [goalWorld] around [wallColliders] and plays move effects.
  ///
  /// [pathCellSize] must match the BSP maze cell size in world units. Using a
  /// finer grid than the actual dungeon misaligns sampled cell centers with
  /// walkable positions and makes [findPathGridAStar] mark corridor tiles
  /// blocked or snap goals to the wrong tile.
  void navigateTowardWorldGoal(
    Vector2 goalWorld, {
    required Iterable<PositionComponent> wallColliders,
    required Rect gridBounds,
    required double pathCellSize,
  }) {
    clearMovement();

    final obstacles = <Rect>[
      for (final wall in wallColliders) wall.toAbsoluteRect(),
    ];

    final path = findPathGridAStar(
      gridBounds: gridBounds,
      cellSize: pathCellSize,
      startWorld: position.clone(),
      goalWorld: goalWorld,
      obstacleRects: obstacles,
      agentSize: collisionExtent,
      allowDiagonal: false,
    );
    if (path.isEmpty) return;

    final route = simplifyAxisAlignedPath(path);
    // Only skip numerically duplicate points. A larger threshold used to skip
    // "short" legs when the player was already near the first cell center
    // caused the next MoveEffect to jump straight to a later waypoint — a
    // chord through door corners — wall collision then cleared the whole path.
    const minStep2 = 0.25; // 0.5 world units; squared
    final effects = <Effect>[];
    var from = position.clone();
    for (final waypoint in route) {
      if ((waypoint - from).length2 < minStep2) continue;
      final dest = waypoint.clone();
      effects.add(
        MoveEffect.to(
          dest,
          EffectController(speed: moveSpeed, curve: Curves.linear),
          target: this,
          onComplete: () => position.setFrom(dest),
        ),
      );
      from = waypoint;
    }
    if (effects.isEmpty) return;
    if (effects.length == 1) {
      add(effects.single);
    } else {
      add(SequenceEffect(effects));
    }
  }

  @override
  bool onComponentTypeCheck(PositionComponent other) {
    return other is WallCollider;
  }

  @override
  void onCollisionStart(
    Set<Vector2> intersectionPoints,
    PositionComponent other,
  ) {
    super.onCollisionStart(intersectionPoints, other);
    if (other is! WallCollider) return;
    clearMovement();
  }
}
