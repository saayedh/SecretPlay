import 'dart:math';
import 'package:flutter/material.dart';
import 'moto_race_engine.dart';

/// Pseudo-3D OutRun-style neon vector renderer for [MotoRaceEngine].
class MotoRacePainter extends CustomPainter {
  final MotoRaceEngine engine;

  static const List<Offset> _starCoords = [
    Offset(0.08, 0.06),
    Offset(0.17, 0.14),
    Offset(0.24, 0.04),
    Offset(0.35, 0.11),
    Offset(0.46, 0.05),
    Offset(0.58, 0.13),
    Offset(0.67, 0.07),
    Offset(0.76, 0.16),
    Offset(0.84, 0.06),
    Offset(0.92, 0.12),
    Offset(0.12, 0.21),
    Offset(0.31, 0.19),
    Offset(0.63, 0.22),
    Offset(0.88, 0.23),
  ];

  MotoRacePainter(this.engine) : super(repaint: engine);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final theme = engine.currentTheme;
    final double horizonY = size.height * 0.34;

    canvas.save();

    // Crash camera shake
    if (engine.crashShakeTimer > 0) {
      final shakeAmp = (engine.crashShakeTimer / 0.45) * 9.0;
      final dx = sin(engine.crashShakeTimer * 95.0) * shakeAmp;
      final dy = cos(engine.crashShakeTimer * 110.0) * (shakeAmp * 0.6);
      canvas.translate(dx, dy);
    }

    _paintSkyAndHorizon(canvas, size, horizonY, theme);
    _paintPerspectiveHighway(canvas, size, horizonY, theme);
    _paintEntities(canvas, size, horizonY, theme);
    _paintPlayerMotorcycle(canvas, size, horizonY, theme);
    _paintSpeedLinesAndFx(canvas, size, theme);

    canvas.restore();
  }

  double _perspectiveY(double p, double horizonY, double height) {
    return horizonY + (height - horizonY) * pow(p, 1.85);
  }

  double _roadCenterX(double p, double width) {
    return width * 0.5 +
        engine.roadCurve * width * 0.24 * pow(1.0 - p, 2.0) -
        engine.playerX * width * 0.085 * p;
  }

  double _roadHalfWidth(double p, double width) {
    return width * (0.045 + 0.50 * pow(p, 1.35));
  }

  void _paintSkyAndHorizon(
    Canvas canvas,
    Size size,
    double horizonY,
    MotoTrackTheme theme,
  ) {
    final skyRect = Rect.fromLTWH(0, 0, size.width, horizonY + 4);
    final skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [theme.skyTop, theme.skyHorizon],
      ).createShader(skyRect);
    canvas.drawRect(skyRect, skyPaint);

    // Stars
    final starPaint = Paint()..color = Colors.white.withOpacity(0.55);
    for (int i = 0; i < _starCoords.length; i++) {
      final pt = _starCoords[i];
      final twinkle = 0.65 + 0.35 * sin(engine.roadOffset * pi * 2 + i);
      starPaint.color = Colors.white.withOpacity(0.35 * twinkle);
      canvas.drawCircle(
        Offset(pt.dx * size.width, pt.dy * size.height),
        i.isEven ? 1.5 : 1.0,
        starPaint,
      );
    }

    // Synthwave sun with scanlines
    final sunCenterX = size.width * 0.5 + engine.roadCurve * size.width * 0.14;
    final sunRadius = size.width * 0.145;
    final sunCenter = Offset(sunCenterX, horizonY - sunRadius * 0.26);

    final sunGlow = Paint()
      ..color = theme.sunColor.withOpacity(0.28)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 26);
    canvas.drawCircle(sunCenter, sunRadius * 1.25, sunGlow);

    canvas.save();
    final sunPath = Path()
      ..addOval(Rect.fromCircle(center: sunCenter, radius: sunRadius));
    canvas.clipPath(sunPath);
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, horizonY + 1));

    final sunPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFFFF3B0),
          theme.sunColor,
          theme.skyHorizon,
        ],
      ).createShader(Rect.fromCircle(center: sunCenter, radius: sunRadius));
    canvas.drawCircle(sunCenter, sunRadius, sunPaint);

    // Retro horizontal scanline cutouts
    final cutPaint = Paint()..color = theme.skyHorizon.withOpacity(0.85);
    for (int s = 0; s < 5; s++) {
      final barY = sunCenter.dy + sunRadius * (0.08 + s * 0.16);
      canvas.drawRect(
        Rect.fromLTWH(
          sunCenterX - sunRadius,
          barY,
          sunRadius * 2,
          2.0 + s * 1.3,
        ),
        cutPaint,
      );
    }
    canvas.restore();

    // Parallax Cyber Mountains silhouette
    final double mountainShift = -engine.roadCurve * size.width * 0.10;
    final mountainPath = Path()..moveTo(-40, horizonY + 2);
    const List<double> peaks = [
      0.0, 0.24, 0.12, 0.34, 0.18, 0.42, 0.15, 0.30, 0.22, 0.38, 0.14, 0.28, 0.0,
    ];
    for (int i = 0; i < peaks.length; i++) {
      final x = -30 + (size.width + 60) * (i / (peaks.length - 1)) + mountainShift;
      final y = horizonY - peaks[i] * horizonY * 0.42;
      mountainPath.lineTo(x, y);
    }
    mountainPath.lineTo(size.width + 40, horizonY + 2);
    mountainPath.close();

    canvas.drawPath(
      mountainPath,
      Paint()..color = const Color(0xFF0A0C1A),
    );
    canvas.drawPath(
      mountainPath,
      Paint()
        ..color = theme.accentSecondary.withOpacity(0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Horizon neon glow line
    canvas.drawLine(
      Offset(0, horizonY),
      Offset(size.width, horizonY),
      Paint()
        ..color = theme.accentPrimary.withOpacity(0.65)
        ..strokeWidth = 2.0,
    );
  }

  void _paintPerspectiveHighway(
    Canvas canvas,
    Size size,
    double horizonY,
    MotoTrackTheme theme,
  ) {
    // Ground backdrop below horizon
    final groundRect = Rect.fromLTWH(0, horizonY, size.width, size.height - horizonY);
    canvas.drawRect(
      groundRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.skyHorizon.withOpacity(0.55),
            const Color(0xFF05070E),
          ],
        ).createShader(groundRect),
    );

    const int segments = 28;
    for (int i = 0; i < segments; i++) {
      final double p0 = i / segments;
      final double p1 = (i + 1) / segments;

      final double y0 = _perspectiveY(p0, horizonY, size.height);
      final double y1 = _perspectiveY(p1, horizonY, size.height);

      final double cx0 = _roadCenterX(p0, size.width);
      final double cx1 = _roadCenterX(p1, size.width);
      final double hw0 = _roadHalfWidth(p0, size.width);
      final double hw1 = _roadHalfWidth(p1, size.width);

      final double worldBand = ((1.0 - p0) * 6.0 + engine.roadOffset * 2.0);
      final bool isAltBand = worldBand.floor().isEven;

      // Ground horizon grid accent lines
      if (i % 2 == 0) {
        canvas.drawLine(
          Offset(0, y0),
          Offset(size.width, y0),
          Paint()
            ..color = theme.accentSecondary.withOpacity(0.08 + p0 * 0.08)
            ..strokeWidth = 1.0,
        );
      }

      // Asphalt strip
      final roadPath = Path()
        ..moveTo(cx0 - hw0, y0)
        ..lineTo(cx0 + hw0, y0)
        ..lineTo(cx1 + hw1, y1 + 0.8)
        ..lineTo(cx1 - hw1, y1 + 0.8)
        ..close();

      canvas.drawPath(
        roadPath,
        Paint()
          ..color = isAltBand
              ? theme.roadSurface
              : Color.lerp(theme.roadSurface, Colors.black, 0.22)!,
      );

      // Left & Right rumble curbs
      final double curb0 = hw0 * 0.075;
      final double curb1 = hw1 * 0.075;
      final curbColor = isAltBand ? theme.accentPrimary : Colors.white.withOpacity(0.85);
      final curbPaint = Paint()..color = curbColor;

      final leftCurb = Path()
        ..moveTo(cx0 - hw0 - curb0, y0)
        ..lineTo(cx0 - hw0, y0)
        ..lineTo(cx1 - hw1, y1 + 0.8)
        ..lineTo(cx1 - hw1 - curb1, y1 + 0.8)
        ..close();
      canvas.drawPath(leftCurb, curbPaint);

      final rightCurb = Path()
        ..moveTo(cx0 + hw0, y0)
        ..lineTo(cx0 + hw0 + curb0, y0)
        ..lineTo(cx1 + hw1 + curb1, y1 + 0.8)
        ..lineTo(cx1 + hw1, y1 + 0.8)
        ..close();
      canvas.drawPath(rightCurb, curbPaint);

      // 4-lane dividers (3 dashed interior dividers at -0.48, 0.0, +0.48 normalized)
      if (isAltBand && i > 1) {
        final lanePaint = Paint()
          ..color = theme.accentSecondary.withOpacity(0.48 + p0 * 0.35)
          ..strokeWidth = max(1.0, 1.0 + p1 * 2.2);
        for (final laneDiv in const [-0.48, 0.0, 0.48]) {
          canvas.drawLine(
            Offset(cx0 + laneDiv * hw0, y0),
            Offset(cx1 + laneDiv * hw1, y1),
            lanePaint,
          );
        }
      }

      // Roadside Neon Pylons on every 4th band
      if (i > 2 && i % 4 == 0 && isAltBand) {
        final double pylonH = 12.0 + p1 * 56.0;
        final double pylonW = max(2.0, 2.0 + p1 * 4.5);
        final pylonPaint = Paint()
          ..color = theme.accentSecondary.withOpacity(0.55 + p1 * 0.35);

        final lx = cx1 - hw1 - curb1 - 8 - p1 * 16;
        final rx = cx1 + hw1 + curb1 + 8 + p1 * 16;
        canvas.drawRect(Rect.fromLTWH(lx - pylonW / 2, y1 - pylonH, pylonW, pylonH), pylonPaint);
        canvas.drawRect(Rect.fromLTWH(rx - pylonW / 2, y1 - pylonH, pylonW, pylonH), pylonPaint);

        // Glowing top bulb
        final bulbPaint = Paint()..color = theme.accentPrimary;
        canvas.drawCircle(Offset(lx, y1 - pylonH), pylonW * 0.9, bulbPaint);
        canvas.drawCircle(Offset(rx, y1 - pylonH), pylonW * 0.9, bulbPaint);
      }
    }
  }

  void _paintEntities(
    Canvas canvas,
    Size size,
    double horizonY,
    MotoTrackTheme theme,
  ) {
    if (engine.entities.isEmpty) return;

    // Sort far-to-near (largest z first)
    final sorted = List<TrafficEntity>.from(engine.entities)
      ..sort((a, b) => b.z.compareTo(a.z));

    for (final entity in sorted) {
      if (entity.z > 0.99 || entity.z < -0.05) continue;
      final double p = (1.0 - entity.z).clamp(0.0, 1.05);
      final double y = _perspectiveY(p, horizonY, size.height);
      final double cx =
          _roadCenterX(p, size.width) + entity.lane * _roadHalfWidth(p, size.width);
      final double scale = 0.14 + 0.95 * pow(p, 1.42);

      if (entity.kind == TrafficEntityKind.turboOrb) {
        _paintTurboOrb(canvas, Offset(cx, y - 14 * scale), scale);
      } else {
        _paintTrafficVehicle(canvas, Offset(cx, y), scale, entity);
      }
    }
  }

  void _paintTurboOrb(Canvas canvas, Offset center, double scale) {
    final double r = 18.0 * scale;
    final double pulse = 1.0 + 0.15 * sin(engine.roadOffset * pi * 6);

    canvas.drawCircle(
      center,
      r * 1.55 * pulse,
      Paint()
        ..color = const Color(0xFFFFD60A).withOpacity(0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = const Color(0xFFFFD60A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1.8, 3.2 * scale),
    );
    canvas.drawCircle(
      center,
      r * 0.52,
      Paint()..color = const Color(0xFFFFF59D),
    );
  }

  void _paintTrafficVehicle(
    Canvas canvas,
    Offset baseCenter,
    double scale,
    TrafficEntity entity,
  ) {
    final bool isTruck = entity.kind == TrafficEntityKind.cyberTruck;
    final double w = (isTruck ? 74.0 : 62.0) * scale;
    final double h = (isTruck ? 56.0 : 38.0) * scale;
    final double left = baseCenter.dx - w / 2;
    final double top = baseCenter.dy - h;

    // Ground shadow + neon underglow
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(baseCenter.dx, baseCenter.dy + 2 * scale),
        width: w * 1.08,
        height: 11 * scale,
      ),
      Paint()..color = Colors.black.withOpacity(0.65),
    );
    canvas.drawLine(
      Offset(left + w * 0.14, baseCenter.dy - 1 * scale),
      Offset(left + w * 0.86, baseCenter.dy - 1 * scale),
      Paint()
        ..color = entity.color.withOpacity(0.55)
        ..strokeWidth = max(1.5, 3.0 * scale),
    );

    // Lower chassis
    // Ground shadow beneath vehicle
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(left + w * 0.5, top + h * 0.96),
        width: w * 1.12,
        height: max(4.0, h * 0.22),
      ),
      Paint()..color = Colors.black.withOpacity(0.55),
    );

    // Metallic body with 3D vertical shading
    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top + h * 0.34, w, h * 0.62),
      Radius.circular(6 * scale),
    );
    canvas.drawRRect(
      bodyRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF28324E),
            const Color(0xFF101524),
          ],
        ).createShader(bodyRect.outerRect),
    );
    canvas.drawRRect(
      bodyRect,
      Paint()
        ..color = entity.color.withOpacity(0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1.0, 1.8 * scale),
    );

    // Cabin / tinted rear windshield
    final roofPath = Path()
      ..moveTo(left + w * 0.14, top + h * 0.36)
      ..lineTo(left + w * (isTruck ? 0.18 : 0.24), top)
      ..lineTo(left + w * (isTruck ? 0.82 : 0.76), top)
      ..lineTo(left + w * 0.86, top + h * 0.36)
      ..close();
    canvas.drawPath(
      roofPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF1E2942),
            const Color(0xFF070A12),
          ],
        ).createShader(Rect.fromLTWH(left, top, w, h * 0.36)),
    );
    canvas.drawPath(
      roofPath,
      Paint()
        ..color = entity.color.withOpacity(0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(0.8, 1.4 * scale),
    );

    // Dual glowing red tail-lights
    final tailPaint = Paint()..color = const Color(0xFFFF2A55);
    final double lightW = w * 0.18;
    final double lightH = h * 0.15;
    final double lightY = top + h * 0.56;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left + w * 0.09, lightY, lightW, lightH),
        Radius.circular(2 * scale),
      ),
      tailPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left + w * 0.73, lightY, lightW, lightH),
        Radius.circular(2 * scale),
      ),
      tailPaint,
    );
  }

  void _paintPlayerMotorcycle(
    Canvas canvas,
    Size size,
    double horizonY,
    MotoTrackTheme theme,
  ) {
    const double p = 0.92;
    final double bikeY = _perspectiveY(p, horizonY, size.height) - 18.0;
    final double bikeX =
        _roadCenterX(p, size.width) + engine.playerX * _roadHalfWidth(p, size.width);

    canvas.save();
    canvas.translate(bikeX, bikeY);
    canvas.rotate(engine.leanAngle * 0.24);

    // Headlight beam cone projecting onto asphalt ahead
    if (engine.status == MotoRaceStatus.racing) {
      final beamPath = Path()
        ..moveTo(-10, -42)
        ..lineTo(-68, -220)
        ..lineTo(68, -220)
        ..lineTo(10, -42)
        ..close();
      canvas.drawPath(
        beamPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              Colors.white.withOpacity(0.16),
              Colors.white.withOpacity(0.0),
            ],
          ).createShader(const Rect.fromLTWH(-70, -220, 140, 180)),
      );
    }

    // Ground shadow beneath motorcycle
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(0, 14), width: 68, height: 20),
      Paint()..color = Colors.black.withOpacity(0.72),
    );

    // Nitro exhaust flames
    final bool boosting = engine.isNitroActive && engine.nitro > 0.05;
    final double flameLen = boosting
        ? 26.0 + 12.0 * sin(engine.roadOffset * pi * 14).abs()
        : 6.0;
    if (engine.status == MotoRaceStatus.racing) {
      for (final ex in const [-14.0, 14.0]) {
        final flamePath = Path()
          ..moveTo(ex - 4, 2)
          ..lineTo(ex, 2 + flameLen)
          ..lineTo(ex + 4, 2)
          ..close();
        canvas.drawPath(
          flamePath,
          Paint()
            ..color = boosting
                ? const Color(0xFF00E5FF)
                : theme.accentPrimary.withOpacity(0.55),
        );
        if (boosting) {
          canvas.drawCircle(
            Offset(ex, 6),
            8,
            Paint()
              ..color = const Color(0xFF00FFA3).withOpacity(0.35)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
          );
        }
      }
    }

    // Wide rear racing tire
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-12, -16, 24, 34),
        const Radius.circular(8),
      ),
      Paint()..color = const Color(0xFF12151E),
    );
    // Tire tread highlight scrolling with roadOffset
    final double treadY = -10 + ((engine.roadOffset * 20) % 16);
    canvas.drawLine(
      Offset(-7, treadY),
      Offset(7, treadY),
      Paint()
        ..color = Colors.white.withOpacity(0.18)
        ..strokeWidth = 2.0,
    );

    // Twin exhaust cans
    for (final ex in const [-16.0, 10.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(ex, -10, 6, 15),
          const Radius.circular(3),
        ),
        Paint()..color = const Color(0xFF5A6580),
      );
    }

    // Sculpted rear superbike fairing with metallic gradient
    final fairingPath = Path()
      ..moveTo(-22, -26)
      ..lineTo(-10, -46)
      ..lineTo(10, -46)
      ..lineTo(22, -26)
      ..lineTo(13, -6)
      ..lineTo(-13, -6)
      ..close();
    canvas.drawPath(
      fairingPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2D395C), Color(0xFF111626)],
        ).createShader(const Rect.fromLTWH(-22, -46, 44, 40)),
    );
    canvas.drawPath(
      fairingPath,
      Paint()
        ..color = theme.accentPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Aggressive LED tail-light bar + brake flare
    if (engine.isBraking) {
      canvas.drawCircle(
        const Offset(0, -21),
        18,
        Paint()
          ..color = const Color(0xFFFF1744).withOpacity(0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-12, -23, 24, 5),
        const Radius.circular(2.5),
      ),
      Paint()
        ..color = engine.isBraking
            ? const Color(0xFFFF5277)
            : const Color(0xFFFF2A55),
    );

    // Rider torso & leather jacket
    final torsoPath = Path()
      ..moveTo(-18, -32)
      ..lineTo(-13, -64)
      ..lineTo(13, -64)
      ..lineTo(18, -32)
      ..close();
    canvas.drawPath(torsoPath, Paint()..color = const Color(0xFF0E1220));
    canvas.drawLine(
      const Offset(-12, -58),
      const Offset(-16, -34),
      Paint()
        ..color = theme.accentSecondary
        ..strokeWidth = 2.2,
    );
    canvas.drawLine(
      const Offset(12, -58),
      const Offset(16, -34),
      Paint()
        ..color = theme.accentSecondary
        ..strokeWidth = 2.2,
    );

    // Aerodynamic helmet + glowing visor strip
    canvas.drawCircle(
      const Offset(0, -76),
      13,
      Paint()..color = const Color(0xFF1E2640),
    );
    canvas.drawCircle(
      const Offset(0, -76),
      13,
      Paint()
        ..color = theme.accentPrimary.withOpacity(0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(0, -76), radius: 9),
      -pi * 0.85,
      pi * 0.70,
      false,
      Paint()
        ..color = theme.accentSecondary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );

    canvas.restore();
  }

  void _paintSpeedLinesAndFx(
    Canvas canvas,
    Size size,
    MotoTrackTheme theme,
  ) {
    if (engine.speedKmh > 235 && engine.status == MotoRaceStatus.racing) {
      final double intensity = ((engine.speedKmh - 235) / 85.0).clamp(0.0, 1.0);
      final linePaint = Paint()
        ..color = theme.accentSecondary.withOpacity(0.22 * intensity)
        ..strokeWidth = 1.6;
      for (int i = 0; i < 8; i++) {
        final bool leftSide = i.isEven;
        final double y = size.height * (0.40 + (i * 0.07));
        final double x0 = leftSide ? 0 : size.width;
        final double len = 28.0 + 36.0 * intensity;
        canvas.drawLine(
          Offset(x0, y),
          Offset(leftSide ? len : size.width - len, y + 18),
          linePaint,
        );
      }
    }

    if (engine.crashShakeTimer > 0 || engine.status == MotoRaceStatus.crashed) {
      final double alpha = engine.crashShakeTimer > 0
          ? (engine.crashShakeTimer / 0.45) * 0.38
          : 0.16;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = const Color(0xFFFF2A55).withOpacity(alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant MotoRacePainter oldDelegate) =>
      oldDelegate.engine != engine;
}
