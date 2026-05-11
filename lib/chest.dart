import 'package:flame/components.dart';
import 'package:flutter/material.dart';

/// Small interactable loot chest (yellow square).
class Chest extends RectangleComponent {
  static const double side = 24;

  Chest({Vector2? position})
    : super(
        position: position ?? Vector2.zero(),
        size: Vector2.all(side),
        paint: Paint()..color = Colors.amber,
        anchor: Anchor.center,
      );
}
