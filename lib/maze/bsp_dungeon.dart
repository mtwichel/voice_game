// Dungeon layout: Binary Space Partitioning as described in
// https://www.roguebasin.com/index.php/Basic_BSP_Dungeon_generation
// (recursive split, random rooms in leaves, corridors between siblings).

import 'dart:math';

import 'package:flame/extensions.dart';

const _minRoom = 4;
const _minLeafToSplit = 2 * _minRoom + 4;

class _BspNode {
  _BspNode({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  final int x;
  final int y;
  final int w;
  final int h;

  _BspNode? left;
  _BspNode? right;

  /// Leaf only: carved room in grid coordinates [col,row] = [x,y].
  int? roomX;
  int? roomY;
  int? roomW;
  int? roomH;
}

/// One BSP leaf chamber (the carved floor rectangle inside a subtree leaf),
/// in grid cell indices: top-left `(x, y)` size `w × h` cells.
class LeafRoomGrid {
  const LeafRoomGrid({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  final int x;
  final int y;
  final int w;
  final int h;
}

/// Result of BSP dungeon generation: walkability grid plus leaf room metadata.
class BspDungeonGeneration {
  const BspDungeonGeneration({required this.grid, required this.leafRooms});

  final List<List<bool>> grid;

  /// Chambers carved by BSP (excluding corridors-only tiles).
  final List<LeafRoomGrid> leafRooms;
}

/// `true` = wall, `false` = walkable floor.
///
/// Prefer [generateBspDungeonWithRooms] when you need explicit chamber bounds.
List<List<bool>> generateBspDungeon({
  required int rows,
  required int cols,
  required Random random,
}) {
  return generateBspDungeonWithRooms(
    rows: rows,
    cols: cols,
    random: random,
  ).grid;
}

/// Same as [generateBspDungeon], plus each BSP leaf “room” rectangle in grid
/// coordinates (used to explain chambers vs corridors to agents).
BspDungeonGeneration generateBspDungeonWithRooms({
  required int rows,
  required int cols,
  required Random random,
}) {
  assert(rows >= 12 && cols >= 12, 'BSP dungeon needs a moderately sized grid');

  final grid = List.generate(rows, (_) => List<bool>.filled(cols, true));

  final root = _buildTree(0, 0, cols, rows, random);
  _carveRooms(root, grid, random);
  _connectTree(root, grid, random);

  final leafRooms = _collectLeafRooms(root);
  return BspDungeonGeneration(grid: grid, leafRooms: leafRooms);
}

List<LeafRoomGrid> _collectLeafRooms(_BspNode node) {
  if (node.left == null) {
    if (node.roomX == null) return [];
    return [
      LeafRoomGrid(
        x: node.roomX!,
        y: node.roomY!,
        w: node.roomW!,
        h: node.roomH!,
      ),
    ];
  }
  return [..._collectLeafRooms(node.left!), ..._collectLeafRooms(node.right!)];
}

_BspNode _buildTree(int x, int y, int w, int h, Random random) {
  final node = _BspNode(x: x, y: y, w: w, h: h);

  final canHSplit = h >= _minLeafToSplit;
  final canVSplit = w >= _minLeafToSplit;

  if (!canHSplit && !canVSplit) {
    return node;
  }

  final horizontalSplit = switch ((canHSplit, canVSplit)) {
    (true, true) => random.nextBool(),
    (true, false) => true,
    _ => false,
  };

  if (horizontalSplit) {
    final minSplit = y + _minRoom + 1;
    final maxSplit = y + h - _minRoom - 2;
    if (maxSplit <= minSplit) {
      return node;
    }
    final splitY = minSplit + random.nextInt(maxSplit - minSplit + 1);
    final hTop = splitY - y;
    final hBot = y + h - splitY;
    node.left = _buildTree(x, y, w, hTop, random);
    node.right = _buildTree(x, splitY, w, hBot, random);
  } else {
    final minSplit = x + _minRoom + 1;
    final maxSplit = x + w - _minRoom - 2;
    if (maxSplit <= minSplit) {
      return node;
    }
    final splitX = minSplit + random.nextInt(maxSplit - minSplit + 1);
    final wLeft = splitX - x;
    final wRight = x + w - splitX;
    node.left = _buildTree(x, y, wLeft, h, random);
    node.right = _buildTree(splitX, y, wRight, h, random);
  }

  return node;
}

void _carveRooms(_BspNode node, List<List<bool>> grid, Random random) {
  if (node.left == null) {
    final margin = 1;
    final maxRw = node.w - 2 * margin;
    final maxRh = node.h - 2 * margin;

    if (maxRw < 1 || maxRh < 1) {
      _carveRect(grid, node.x, node.y, node.w, node.h);
      node.roomX = node.x;
      node.roomY = node.y;
      node.roomW = node.w;
      node.roomH = node.h;
      return;
    }

    if (maxRw < _minRoom || maxRh < _minRoom) {
      _carveRect(grid, node.x, node.y, node.w, node.h);
      node.roomX = node.x;
      node.roomY = node.y;
      node.roomW = node.w;
      node.roomH = node.h;
      return;
    }

    final rw = _minRoom + random.nextInt(maxRw - _minRoom + 1);
    final rh = _minRoom + random.nextInt(maxRh - _minRoom + 1);
    final rx = node.x + margin + random.nextInt(node.w - 2 * margin - rw + 1);
    final ry = node.y + margin + random.nextInt(node.h - 2 * margin - rh + 1);

    _carveRect(grid, rx, ry, rw, rh);
    node.roomX = rx;
    node.roomY = ry;
    node.roomW = rw;
    node.roomH = rh;
    return;
  }

  _carveRooms(node.left!, grid, random);
  _carveRooms(node.right!, grid, random);
}

void _carveRect(List<List<bool>> grid, int x, int y, int w, int h) {
  final rows = grid.length;
  final cols = grid.first.length;
  for (var yy = y; yy < y + h; yy++) {
    for (var xx = x; xx < x + w; xx++) {
      if (yy >= 0 && yy < rows && xx >= 0 && xx < cols) {
        grid[yy][xx] = false;
      }
    }
  }
}

/// Returns a floor cell `(row, col)` inside this subtree for corridor endpoints.
(int r, int c) _connectTree(
  _BspNode node,
  List<List<bool>> grid,
  Random random,
) {
  if (node.left == null) {
    final cx = node.roomX! + node.roomW! ~/ 2;
    final cy = node.roomY! + node.roomH! ~/ 2;
    return (cy, cx);
  }

  final p1 = _connectTree(node.left!, grid, random);
  final p2 = _connectTree(node.right!, grid, random);
  _carveCorridorL(grid, p1, p2, random);
  return p1;
}

/// Z / L-shaped link between two floor cells (RogueBasin “straight or Z”).
void _carveCorridorL(
  List<List<bool>> grid,
  (int r, int c) p1,
  (int r, int c) p2,
  Random random,
) {
  var (r1, c1) = p1;
  var (r2, c2) = p2;

  if (r1 == r2 || c1 == c2) {
    _carveLine(grid, r1, c1, r2, c2);
    return;
  }

  if (random.nextBool()) {
    _carveLine(grid, r1, c1, r1, c2);
    _carveLine(grid, r1, c2, r2, c2);
  } else {
    _carveLine(grid, r1, c1, r2, c1);
    _carveLine(grid, r2, c1, r2, c2);
  }
}

void _carveLine(List<List<bool>> grid, int r1, int c1, int r2, int c2) {
  if (r1 == r2) {
    final lo = min(c1, c2);
    final hi = max(c1, c2);
    for (var c = lo; c <= hi; c++) {
      _carveCell(grid, r1, c);
    }
  } else if (c1 == c2) {
    final lo = min(r1, r2);
    final hi = max(r1, r2);
    for (var r = lo; r <= hi; r++) {
      _carveCell(grid, r, c1);
    }
  }
}

void _carveCell(List<List<bool>> grid, int r, int c) {
  final rows = grid.length;
  final cols = grid.first.length;
  if (r >= 0 && r < rows && c >= 0 && c < cols) {
    grid[r][c] = false;
  }
}

/// World-space centers of each walkable cell (for spawn / chests).
List<Vector2> walkableCellCenters(
  List<List<bool>> grid,
  double cellWorld,
  Vector2 origin,
) {
  final out = <Vector2>[];
  final rows = grid.length;
  final cols = grid.first.length;
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      if (grid[r][c]) continue;
      out.add(
        Vector2(
          origin.x + (c + 0.5) * cellWorld,
          origin.y + (r + 0.5) * cellWorld,
        ),
      );
    }
  }
  return out;
}

/// Merged horizontal runs of wall cells → segments with [Anchor.center].
List<({Vector2 position, Vector2 size})> horizontalMergedWallSegments({
  required List<List<bool>> grid,
  required double cellWorld,
  required Vector2 origin,
}) {
  final rows = grid.length;
  final cols = grid.first.length;
  final out = <({Vector2 position, Vector2 size})>[];

  for (var r = 0; r < rows; r++) {
    var c = 0;
    while (c < cols) {
      while (c < cols && !grid[r][c]) {
        c++;
      }
      if (c >= cols) break;
      final start = c;
      while (c < cols && grid[r][c]) {
        c++;
      }
      final runLen = c - start;
      final w = runLen * cellWorld;
      final h = cellWorld;
      final left = origin.x + start * cellWorld;
      final top = origin.y + r * cellWorld;
      out.add((
        position: Vector2(left + w / 2, top + h / 2),
        size: Vector2(w, h),
      ));
    }
  }
  return out;
}
