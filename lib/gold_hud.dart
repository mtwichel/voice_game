import 'package:flame/components.dart';
import 'package:flutter/material.dart';

/// Viewport-fixed HUD showing gold in the lower-right corner.
class GoldHud extends PositionComponent {
  GoldHud({required this.getGoldCount}) : super(anchor: Anchor.bottomRight);

  final int Function() getGoldCount;

  late TextComponent _label;

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    _label = TextComponent(
      text: _format(),
      anchor: Anchor.bottomRight,
      position: Vector2.zero(),
      textRenderer: TextPaint(
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          shadows: [Shadow(blurRadius: 2, color: Colors.black54)],
        ),
      ),
    );
    add(_label);
  }

  String _format() => 'Gold: ${getGoldCount()}';

  void refresh() {
    if (!isMounted) return;
    _label.text = _format();
  }

  @override
  void onParentResize(Vector2 maxSize) {
    position = Vector2(maxSize.x - 16, maxSize.y - 16);
  }
}
