import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Анимация «серия записалась» на плитке серии: заливка, прыжок,
/// галочка вместо номера и искры.
abstract final class MarkReveal {
  /// Вся анимация.
  static const duration = Duration(milliseconds: 1900);

  /// Шаг между несколькими сериями, отмеченными сразу.
  static const step = Duration(milliseconds: 150);

  /// Размер области искр вокруг плитки.
  static const sparksSize = Size(170, 130);

  static double _seconds(double t) => t * duration.inMilliseconds / 1000;

  /// Доля [t] на отрезке от [from] до [to] секунд, от 0 до 1.
  static double _part(double t, double from, double to) =>
      ((_seconds(t) - from) / (to - from)).clamp(0.0, 1.0);

  /// Заливка слева направо, от 0 до 1.
  static double fill(double t) =>
      Curves.easeOutCubic.transform(_part(t, 0, 0.4));

  /// Прыжок плитки: множитель размера.
  static double scale(double t) {
    final part = _part(t, 0.35, 0.8);
    return 1 + 0.18 * sin(pi * part) * (1 - part * 0.3);
  }

  /// Насколько виден номер: прячется на время галочки.
  static double number(double t) {
    final seconds = _seconds(t);
    if (seconds < 0.4) return 1;
    if (seconds < 0.55) return 1 - _part(t, 0.4, 0.55);
    if (seconds < 1.65) return 0;
    return _part(t, 1.65, 1.85);
  }

  /// Галочка видна (для поиска в тестах и чтобы не рисовать лишнее).
  static bool checkShown(double t) {
    final seconds = _seconds(t);
    return seconds >= 0.4 && seconds < 1.85;
  }

  /// Прозрачность галочки.
  static double checkOpacity(double t) {
    final seconds = _seconds(t);
    if (seconds < 0.55) return _part(t, 0.4, 0.55);
    if (seconds < 1.65) return 1;
    return 1 - _part(t, 1.65, 1.85);
  }

  /// Насколько дорисована галочка.
  static double checkDraw(double t) =>
      Curves.easeOut.transform(_part(t, 0.45, 0.75));

  /// Разлёт искр, от 0 до 1.
  static double sparks(double t) => _part(t, 0.4, 1.15);
}

/// Галочка, которая рисуется по длине линии.
class MarkCheckPainter extends CustomPainter {
  const MarkCheckPainter({required this.progress, required this.opacity});

  final double progress;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || opacity <= 0) return;
    final side = min(size.width, size.height) * 0.55;
    final origin = Offset((size.width - side) / 2, (size.height - side) / 2);
    Offset at(double x, double y) => origin + Offset(x * side, y * side);
    final path = Path()
      ..moveTo(at(0.12, 0.52).dx, at(0.12, 0.52).dy)
      ..lineTo(at(0.4, 0.78).dx, at(0.4, 0.78).dy)
      ..lineTo(at(0.9, 0.24).dx, at(0.9, 0.24).dy);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = Colors.white.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(MarkCheckPainter old) =>
      old.progress != progress || old.opacity != opacity;
}

/// Искры, разлетающиеся из центра.
class MarkSparksPainter extends CustomPainter {
  MarkSparksPainter({required this.progress, required int seed})
    : _sparks = _make(seed);

  final double progress;
  final List<({double angle, double reach, Color color})> _sparks;

  static const _count = 14;
  static const _colors = [
    AppColors.accentText,
    AppColors.accent,
    Colors.white,
    AppColors.toastAction,
    AppColors.favorite,
    AppColors.successText,
  ];

  static List<({double angle, double reach, Color color})> _make(int seed) {
    final random = Random(seed);
    return [
      for (var i = 0; i < _count; i++)
        (
          angle: i / _count * 2 * pi + random.nextDouble() * 0.4,
          reach: 28 + random.nextDouble() * 26,
          color: _colors[i % _colors.length],
        ),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final center = size.center(Offset.zero);
    final travel = Curves.easeOutCubic.transform(progress);
    final paint = Paint();
    for (final spark in _sparks) {
      final offset = Offset(
        cos(spark.angle) * spark.reach * 1.4,
        sin(spark.angle) * spark.reach,
      );
      paint.color = spark.color.withValues(alpha: 1 - progress);
      canvas.drawCircle(
        center + offset * travel,
        lerpDouble(3.6, 1.4, progress)!,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(MarkSparksPainter old) => old.progress != progress;
}
