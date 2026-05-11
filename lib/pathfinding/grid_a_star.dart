import 'dart:math' as math;

import 'package:flame/extensions.dart';

/// Grid A* with optional 8-neighbor connectivity. When [allowDiagonal] is
/// false, only orthogonal steps are used (better for narrow BSP corridors:
/// diagonal segments can sweep the player through inner wall corners).
///
/// A cell is walkable iff a circle of radius [agentSize]/2 centered on that
/// cell's center does not overlap any [obstacleRects] (wall geometry in world
/// space — **not** pre-inflated), matching a circular hitbox of diameter
/// [agentSize]. This
/// matches narrow corridors better than inflating walls and testing small path
/// cells against those inflated rects (which falsely blocks 1-tile-wide halls).
///
/// Returns world-space centers for each step along the route (inclusive of
/// start and goal cells), or an empty list if no path exists.
List<Vector2> findPathGridAStar({
  required Rect gridBounds,
  required double cellSize,
  required Vector2 startWorld,
  required Vector2 goalWorld,
  required List<Rect> obstacleRects,
  required double agentSize,
  bool allowDiagonal = false,
}) {
  if (cellSize <= 0 || agentSize <= 0) return [];

  final originX = gridBounds.left;
  final originY = gridBounds.top;
  final cols = math.max(1, (gridBounds.width / cellSize).ceil());
  final rows = math.max(1, (gridBounds.height / cellSize).ceil());

  int toCx(double wx) => ((wx - originX) / cellSize).floor().clamp(0, cols - 1);
  int toCy(double wy) => ((wy - originY) / cellSize).floor().clamp(0, rows - 1);

  Rect cellRect(int cx, int cy) {
    return Rect.fromLTWH(
      originX + cx * cellSize,
      originY + cy * cellSize,
      cellSize,
      cellSize,
    );
  }

  /// Agent can stand at this cell's center without overlapping a solid wall.
  ///
  /// Uses a circle of radius [agentSize]/2 so walkability matches the
  /// player's [CircleHitbox]; the old axis-aligned square was wider at the
  /// corners and could mark narrow corridor cells blocked incorrectly.
  bool cellBlocked(int cx, int cy) {
    final c = cellRect(cx, cy).center;
    final r = agentSize / 2;
    for (final o in obstacleRects) {
      if (_circleOverlapsRect(c, r, o)) return true;
    }
    return false;
  }

  bool walkable(int cx, int cy) {
    if (cx < 0 || cy < 0 || cx >= cols || cy >= rows) return false;
    return !cellBlocked(cx, cy);
  }

  (int, int)? nearestWalkable(int cx, int cy, int maxRadius) {
    if (walkable(cx, cy)) return (cx, cy);
    for (var r = 1; r <= maxRadius; r++) {
      for (var dx = -r; dx <= r; dx++) {
        for (var dy = -r; dy <= r; dy++) {
          if (math.max(dx.abs(), dy.abs()) != r) continue;
          final nx = cx + dx;
          final ny = cy + dy;
          if (walkable(nx, ny)) return (nx, ny);
        }
      }
    }
    return null;
  }

  final maxR = math.max(cols, rows);
  final startCell = nearestWalkable(
    toCx(startWorld.x),
    toCy(startWorld.y),
    maxR,
  );
  final goalCell = nearestWalkable(toCx(goalWorld.x), toCy(goalWorld.y), maxR);
  if (startCell == null || goalCell == null) return [];

  final (sx, sy) = startCell;
  final (gx, gy) = goalCell;

  if (sx == gx && sy == gy) {
    return [_cellCenter(originX, originY, cellSize, gx, gy)];
  }

  String cellKey(int x, int y) => '$x,$y';
  final startKey = cellKey(sx, sy);
  final goalKey = cellKey(gx, gy);

  final open = <_Node>[];
  final gScore = <String, double>{};
  final cameFrom = <String, String>{};

  double gGet(String k) => gScore[k] ?? double.infinity;

  double heuristic(int px, int py) {
    if (allowDiagonal) {
      return _octileHeuristic(px, py, gx, gy, cellSize);
    }
    final dx = (px - gx).abs();
    final dy = (py - gy).abs();
    return cellSize * (dx + dy);
  }

  void consider(int px, int py, double tentativeG, String fromKey) {
    final k = cellKey(px, py);
    if (tentativeG >= gGet(k)) return;
    gScore[k] = tentativeG;
    cameFrom[k] = fromKey;
    final h = heuristic(px, py);
    open.add(_Node(px, py, tentativeG, tentativeG + h));
  }

  bool canStep(int cx, int cy, int dx, int dy) {
    final nx = cx + dx;
    final ny = cy + dy;
    if (!walkable(nx, ny)) return false;
    if (dx != 0 && dy != 0) {
      if (!walkable(cx + dx, cy) || !walkable(cx, cy + dy)) return false;
    }
    return true;
  }

  gScore[startKey] = 0;
  open.add(_Node(sx, sy, 0, heuristic(sx, sy)));

  final dirs = allowDiagonal ? _dirs8 : _dirs4;

  while (open.isNotEmpty) {
    var bestI = 0;
    var bestF = open[0].f;
    for (var i = 1; i < open.length; i++) {
      if (open[i].f < bestF) {
        bestF = open[i].f;
        bestI = i;
      }
    }
    final cur = open.removeAt(bestI);
    final ck = cellKey(cur.x, cur.y);
    if (cur.g > gGet(ck)) continue;

    if (ck == goalKey) {
      return _reconstructCellCenters(
        cameFrom: cameFrom,
        startKey: startKey,
        goalKey: goalKey,
        originX: originX,
        originY: originY,
        cellSize: cellSize,
      );
    }

    for (final (dx, dy) in dirs) {
      if (!canStep(cur.x, cur.y, dx, dy)) continue;
      final step = allowDiagonal && dx != 0 && dy != 0
          ? cellSize * math.sqrt2
          : cellSize;
      consider(cur.x + dx, cur.y + dy, cur.g + step, ck);
    }
  }

  return [];
}

/// Admissible heuristic for 8-way grid with orthogonal cost [d] and diagonal
/// cost [d] * sqrt(2).
double _octileHeuristic(int ax, int ay, int bx, int by, double d) {
  final dx = (ax - bx).abs();
  final dy = (ay - by).abs();
  final dmin = math.min(dx, dy);
  final dmax = math.max(dx, dy);
  return d * (dmax + dmin * (math.sqrt2 - 1));
}

const _dirs4 = <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];

const _dirs8 = <(int, int)>[
  (1, 0),
  (-1, 0),
  (0, 1),
  (0, -1),
  (1, 1),
  (1, -1),
  (-1, 1),
  (-1, -1),
];

Vector2 _cellCenter(
  double originX,
  double originY,
  double cellSize,
  int cx,
  int cy,
) {
  return Vector2(
    originX + (cx + 0.5) * cellSize,
    originY + (cy + 0.5) * cellSize,
  );
}

List<Vector2> _reconstructCellCenters({
  required Map<String, String> cameFrom,
  required String startKey,
  required String goalKey,
  required double originX,
  required double originY,
  required double cellSize,
}) {
  final keys = <String>[goalKey];
  var k = goalKey;
  while (k != startKey) {
    final p = cameFrom[k];
    if (p == null) return [];
    keys.add(p);
    k = p;
  }
  _reverseList(keys);

  final out = <Vector2>[];
  for (final ck in keys) {
    final parts = ck.split(',');
    final cx = int.parse(parts[0]);
    final cy = int.parse(parts[1]);
    out.add(_cellCenter(originX, originY, cellSize, cx, cy));
  }
  return out;
}

void _reverseList<T>(List<T> list) {
  for (var i = 0, j = list.length - 1; i < j; i++, j--) {
    final t = list[i];
    list[i] = list[j];
    list[j] = t;
  }
}

class _Node {
  _Node(this.x, this.y, this.g, this.f);
  final int x;
  final int y;
  final double g;
  final double f;
}

/// [agentRadius] is [agentSize]/2 in [cellBlocked].
bool _circleOverlapsRect(Offset c, double agentRadius, Rect o) {
  final nx = c.dx.clamp(o.left, o.right);
  final ny = c.dy.clamp(o.top, o.bottom);
  final dx = c.dx - nx;
  final dy = c.dy - ny;
  return dx * dx + dy * dy <= agentRadius * agentRadius;
}
