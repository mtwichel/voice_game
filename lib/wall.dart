import 'package:flame/collisions.dart';
import 'package:flame/components.dart';
import 'package:flutter/material.dart';

import 'package:voice_game/wall_collider.dart';

/// Static world wall segment (red, with hitbox).
class Wall extends RectangleComponent with WallCollider {
  Wall({required super.size, super.position, super.anchor = Anchor.center})
    : super(paint: Paint()..color = Colors.red);

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    add(RectangleHitbox());
  }
}
