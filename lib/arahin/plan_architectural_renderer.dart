import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'building_footprint.dart';

/// Renders crisp, publication-grade 2D CAD/architectural floorplan base PNGs
/// (edge-to-edge structural walls, partition rooms, swing-door arcs, window
/// mullions, ceramic/wood hatches, furniture, stairs, lifts, and carport cars)
/// tailored to a target building's real OSM [BuildingFootprint].
///
/// Visual language harmonizes with ARAHIN's bundled reference floor plans
/// (`rumah-hikari-l1.png`, `tower2-l7.png`, and `tower2-l10.png`).
class ArchitecturalFloorplateRenderer {
  const ArchitecturalFloorplateRenderer._();

  static const _creamHall = Color(0xffFBF9F3);
  static const _sageRoom = Color(0xffE6EFEA);
  static const _wetTile = Color(0xffE4EDF1);
  static const _serviceSand = Color(0xffF2E5BC);
  static const _stairTone = Color(0xffEFE9DA);
  static const _woodFloor = Color(0xffF6F1E6);
  static const _outerWall = Color(0xff1F332B);
  static const _innerWall = Color(0xff587266);
  static const _thinLine = Color(0xff6B7E75);
  static const _faintGrid = Color(0xffCBD7DC);

  static Future<Uint8List> render({
    required String templateId,
    required BuildingFootprint footprint,
    int maxDimension = 960,
  }) async {
    final clampedMax = maxDimension.clamp(64, 2048);
    final minDim = math.min(320, clampedMax);
    final aspect = footprint.aspectRatio.clamp(0.42, 2.4);
    final int outW;
    final int outH;
    if (aspect >= 1.0) {
      outW = clampedMax;
      outH = (clampedMax / aspect).round().clamp(minDim, clampedMax);
    } else {
      outH = clampedMax;
      outW = (clampedMax * aspect).round().clamp(minDim, clampedMax);
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final size = Size(outW.toDouble(), outH.toDouble());

    // Clip to non-rectangular OSM building polygon (L/U/T shapes) when present
    if (footprint.isNonRectangular && footprint.uvPolygon.length >= 3) {
      final clip = Path()
        ..moveTo(
          footprint.uvPolygon.first.u * size.width,
          footprint.uvPolygon.first.v * size.height,
        );
      for (var i = 1; i < footprint.uvPolygon.length; i++) {
        clip.lineTo(
          footprint.uvPolygon[i].u * size.width,
          footprint.uvPolygon[i].v * size.height,
        );
      }
      clip.close();
      canvas.clipPath(clip);
    }

    // Warm paper interior floorplate base
    canvas.drawRect(Offset.zero & size, Paint()..color = _creamHall);

    switch (templateId) {
      case 'house_floor1':
        _paintHouseFloor1(canvas, size);
      case 'house_upper':
        _paintHouseUpper(canvas, size);
      case 'boarding_house':
        _paintBoardingHouse(canvas, size);
      case 'office_grid':
        _paintCampusCorridor(canvas, size, footprint, isOffice: true);
      case 'wing_l':
        _paintWingLayout(canvas, size, isUShape: false);
      case 'atrium_u':
        _paintWingLayout(canvas, size, isUShape: true);
      case 'lab_auditorium':
        _paintLabAuditorium(canvas, size);
      default:
        _paintCampusCorridor(canvas, size, footprint, isOffice: false);
    }

    // Crisp outer structural perimeter wall
    final outerStroke = (math.min(size.width, size.height) * 0.016).clamp(
      5.0,
      11.0,
    );
    if (footprint.isNonRectangular && footprint.uvPolygon.length >= 3) {
      final border = Path()
        ..moveTo(
          footprint.uvPolygon.first.u * size.width,
          footprint.uvPolygon.first.v * size.height,
        );
      for (var i = 1; i < footprint.uvPolygon.length; i++) {
        border.lineTo(
          footprint.uvPolygon[i].u * size.width,
          footprint.uvPolygon[i].v * size.height,
        );
      }
      border.close();
      canvas.drawPath(
        border,
        Paint()
          ..color = _outerWall
          ..style = PaintingStyle.stroke
          ..strokeWidth = outerStroke
          ..strokeJoin = StrokeJoin.miter,
      );
    } else {
      canvas.drawRect(
        Rect.fromLTWH(
          outerStroke / 2,
          outerStroke / 2,
          size.width - outerStroke,
          size.height - outerStroke,
        ),
        Paint()
          ..color = _outerWall
          ..style = PaintingStyle.stroke
          ..strokeWidth = outerStroke,
      );
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(outW, outH);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData!.buffer.asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }

  static Rect _r(Size s, double u0, double v0, double u1, double v1) =>
      Rect.fromLTRB(s.width * u0, s.height * v0, s.width * u1, s.height * v1);

  static void _wallLine(
    Canvas c,
    Size s,
    double u0,
    double v0,
    double u1,
    double v1, {
    bool structural = false,
  }) {
    final stroke = (math.min(s.width, s.height) * (structural ? 0.015 : 0.010))
        .clamp(3.0, 9.0);
    c.drawLine(
      Offset(s.width * u0, s.height * v0),
      Offset(s.width * u1, s.height * v1),
      Paint()
        ..color = structural ? _outerWall : _innerWall
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.square,
    );
  }

  static void _drawTileGrid(Canvas c, Rect rect, {double step = 22}) {
    final p = Paint()
      ..color = _faintGrid
      ..strokeWidth = 1.0;
    for (double x = rect.left + step; x < rect.right; x += step) {
      c.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), p);
    }
    for (double y = rect.top + step; y < rect.bottom; y += step) {
      c.drawLine(Offset(rect.left, y), Offset(rect.right, y), p);
    }
  }

  static void _drawWoodPlanks(Canvas c, Rect rect, {double step = 14}) {
    final p = Paint()
      ..color = const Color(0xffE5DEC9)
      ..strokeWidth = 1.0;
    for (double y = rect.top + step; y < rect.bottom; y += step) {
      c.drawLine(Offset(rect.left, y), Offset(rect.right, y), p);
    }
  }

  static void _drawDoorSwing(
    Canvas c,
    Offset hinge,
    double radius,
    double startAngleRad,
    double sweepRad,
  ) {
    final arcPaint = Paint()
      ..color = _thinLine
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final leafPaint = Paint()
      ..color = _outerWall
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    c.drawArc(
      Rect.fromCircle(center: hinge, radius: radius),
      startAngleRad,
      sweepRad,
      false,
      arcPaint,
    );
    final openEnd = Offset(
      hinge.dx + math.cos(startAngleRad + sweepRad) * radius,
      hinge.dy + math.sin(startAngleRad + sweepRad) * radius,
    );
    c.drawLine(hinge, openEnd, leafPaint);
  }

  static void _drawDoubleDoor(Canvas c, Offset center, double width, bool opensUp) {
    final half = width / 2;
    // Clear wall opening
    c.drawLine(
      Offset(center.dx - half, center.dy),
      Offset(center.dx + half, center.dy),
      Paint()
        ..color = _creamHall
        ..strokeWidth = 10,
    );
    if (opensUp) {
      _drawDoorSwing(c, Offset(center.dx - half, center.dy), half, 0, -math.pi / 2);
      _drawDoorSwing(
        c,
        Offset(center.dx + half, center.dy),
        half,
        math.pi,
        math.pi / 2,
      );
    } else {
      _drawDoorSwing(c, Offset(center.dx - half, center.dy), half, 0, math.pi / 2);
      _drawDoorSwing(
        c,
        Offset(center.dx + half, center.dy),
        half,
        math.pi,
        -math.pi / 2,
      );
    }
  }

  static void _drawWindow(Canvas c, Offset a, Offset b) {
    c.drawLine(
      a,
      b,
      Paint()
        ..color = const Color(0xffD8EBF5)
        ..strokeWidth = 8,
    );
    c.drawLine(
      a,
      b,
      Paint()
        ..color = _outerWall
        ..strokeWidth = 2.2,
    );
  }

  static void _drawBed(Canvas c, Rect rect, {bool doubleBed = true}) {
    final fill = Paint()..color = Colors.white;
    final blanket = Paint()..color = const Color(0xffDCECE3);
    final stroke = Paint()
      ..color = _outerWall
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final r = RRect.fromRectAndRadius(rect, const Radius.circular(6));
    c.drawRRect(r, fill);
    c.drawRect(
      Rect.fromLTRB(
        rect.left,
        rect.top + rect.height * 0.36,
        rect.right,
        rect.bottom,
      ),
      blanket,
    );
    c.drawLine(
      Offset(rect.left, rect.top + rect.height * 0.36),
      Offset(rect.right, rect.top + rect.height * 0.36),
      stroke,
    );
    if (doubleBed) {
      final pw = rect.width * 0.38;
      final ph = rect.height * 0.20;
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(rect.left + rect.width * 0.08, rect.top + rect.height * 0.08, pw, ph),
          const Radius.circular(4),
        ),
        stroke,
      );
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(rect.right - rect.width * 0.08 - pw, rect.top + rect.height * 0.08, pw, ph),
          const Radius.circular(4),
        ),
        stroke,
      );
    } else {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            rect.left + rect.width * 0.16,
            rect.top + rect.height * 0.08,
            rect.width * 0.68,
            rect.height * 0.20,
          ),
          const Radius.circular(4),
        ),
        stroke,
      );
    }
    c.drawRRect(r, stroke);
  }

  static void _drawCar(Canvas c, Rect rect) {
    final fill = Paint()..color = Colors.white;
    final glass = Paint()..color = const Color(0xffDDE8EE);
    final stroke = Paint()
      ..color = _outerWall
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;
    final body = RRect.fromRectAndRadius(
      rect,
      Radius.circular(rect.width * 0.28),
    );
    c.drawRRect(body, fill);
    final front = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        rect.left + rect.width * 0.12,
        rect.top + rect.height * 0.22,
        rect.width * 0.76,
        rect.height * 0.17,
      ),
      const Radius.circular(8),
    );
    final rear = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        rect.left + rect.width * 0.15,
        rect.top + rect.height * 0.68,
        rect.width * 0.70,
        rect.height * 0.12,
      ),
      const Radius.circular(6),
    );
    c.drawRRect(front, glass);
    c.drawRRect(front, stroke..strokeWidth = 2.0);
    c.drawRRect(rear, glass);
    c.drawRRect(rear, stroke);
    // Side mirrors
    c.drawOval(
      Rect.fromLTWH(rect.left - rect.width * 0.10, rect.top + rect.height * 0.29, rect.width * 0.11, rect.height * 0.06),
      stroke,
    );
    c.drawOval(
      Rect.fromLTWH(rect.right - rect.width * 0.01, rect.top + rect.height * 0.29, rect.width * 0.11, rect.height * 0.06),
      stroke,
    );
    c.drawRRect(body, stroke..strokeWidth = 3.2);
  }

  static void _drawStairs(Canvas c, Rect rect, {bool horizontalSteps = true}) {
    c.drawRect(rect, Paint()..color = _stairTone);
    final line = Paint()
      ..color = _thinLine
      ..strokeWidth = 1.8;
    const steps = 8;
    if (horizontalSteps) {
      for (var i = 1; i < steps; i++) {
        final y = rect.top + rect.height * i / steps;
        c.drawLine(Offset(rect.left, y), Offset(rect.right, y), line);
      }
      // Directional up arrow
      final midX = rect.center.dx;
      c.drawLine(
        Offset(midX, rect.bottom - 10),
        Offset(midX, rect.top + 10),
        Paint()
          ..color = _outerWall
          ..strokeWidth = 2.2,
      );
      c.drawPath(
        Path()
          ..moveTo(midX - 8, rect.top + 20)
          ..lineTo(midX, rect.top + 10)
          ..lineTo(midX + 8, rect.top + 20),
        Paint()
          ..color = _outerWall
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    } else {
      for (var i = 1; i < steps; i++) {
        final x = rect.left + rect.width * i / steps;
        c.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), line);
      }
      final midY = rect.center.dy;
      c.drawLine(
        Offset(rect.left + 10, midY),
        Offset(rect.right - 10, midY),
        Paint()
          ..color = _outerWall
          ..strokeWidth = 2.2,
      );
    }
    c.drawRect(
      rect,
      Paint()
        ..color = _innerWall
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );
  }

  static void _drawToiletAndSink(Canvas c, Rect bathRect) {
    final stroke = Paint()
      ..color = _outerWall
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final white = Paint()..color = Colors.white;
    // Sink vanity top-left
    final vanity = Rect.fromLTWH(
      bathRect.left + 8,
      bathRect.top + 8,
      bathRect.width * 0.34,
      bathRect.height * 0.24,
    );
    c.drawRect(vanity, white);
    c.drawRect(vanity, stroke);
    c.drawCircle(
      vanity.center,
      math.min(vanity.width, vanity.height) * 0.34,
      stroke,
    );
    // Toilet top-center-right
    final tank = Rect.fromLTWH(
      bathRect.left + bathRect.width * 0.50,
      bathRect.top + 8,
      bathRect.width * 0.22,
      bathRect.height * 0.11,
    );
    final bowl = Rect.fromLTWH(
      bathRect.left + bathRect.width * 0.52,
      tank.bottom,
      bathRect.width * 0.18,
      bathRect.height * 0.24,
    );
    c.drawRect(tank, white);
    c.drawRect(tank, stroke);
    c.drawOval(bowl, white);
    c.drawOval(bowl, stroke);
    // Corner glass shower enclosure bottom-right
    final shW = bathRect.width * 0.44;
    final shH = bathRect.height * 0.44;
    final shPath = Path()
      ..moveTo(bathRect.right - shW, bathRect.bottom)
      ..lineTo(bathRect.right - shW, bathRect.bottom - shH * 0.55)
      ..lineTo(bathRect.right - shW * 0.55, bathRect.bottom - shH)
      ..lineTo(bathRect.right, bathRect.bottom - shH)
      ..lineTo(bathRect.right, bathRect.bottom)
      ..close();
    c.drawPath(shPath, Paint()..color = const Color(0xffF5FAFC));
    c.drawPath(shPath, stroke);
    c.drawCircle(
      Offset(bathRect.right - 14, bathRect.bottom - 14),
      4.5,
      stroke,
    );
  }

  static void _drawLKitchenAndDining(Canvas c, Rect kitchenRect) {
    final counter = Paint()..color = const Color(0xffF5F0E3);
    final stroke = Paint()
      ..color = _outerWall
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final cw = kitchenRect.width * 0.18;
    final ch = kitchenRect.height * 0.18;
    // Top counter
    final topC = Rect.fromLTWH(
      kitchenRect.left + 8,
      kitchenRect.top + 8,
      kitchenRect.width * 0.78,
      ch,
    );
    // Left counter
    final leftC = Rect.fromLTWH(
      kitchenRect.left + 8,
      kitchenRect.top + 8,
      cw,
      kitchenRect.height * 0.76,
    );
    c.drawRect(topC, counter);
    c.drawRect(leftC, counter);
    c.drawRect(topC, stroke);
    c.drawRect(leftC, stroke);

    // 4-burner stove on top counter
    final stove = Rect.fromLTWH(
      topC.left + topC.width * 0.30,
      topC.top + 4,
      topC.width * 0.24,
      topC.height - 8,
    );
    c.drawRect(stove, Paint()..color = Colors.white);
    c.drawRect(stove, stroke);
    final br = math.min(stove.width, stove.height) * 0.18;
    for (final dx in const [0.3, 0.7]) {
      for (final dy in const [0.32, 0.68]) {
        c.drawCircle(
          Offset(stove.left + stove.width * dx, stove.top + stove.height * dy),
          br,
          stroke,
        );
      }
    }

    // Sink on left counter
    final sink = Rect.fromLTWH(
      leftC.left + 4,
      leftC.top + leftC.height * 0.45,
      leftC.width - 8,
      leftC.height * 0.24,
    );
    c.drawRect(sink, Paint()..color = Colors.white);
    c.drawRect(sink, stroke);

    // Dining table + 4 chairs in center-right of kitchen
    final table = Rect.fromCenter(
      center: Offset(
        kitchenRect.left + kitchenRect.width * 0.56,
        kitchenRect.top + kitchenRect.height * 0.58,
      ),
      width: kitchenRect.width * 0.28,
      height: kitchenRect.height * 0.24,
    );
    c.drawRRect(
      RRect.fromRectAndRadius(table, const Radius.circular(4)),
      Paint()..color = Colors.white,
    );
    c.drawRRect(
      RRect.fromRectAndRadius(table, const Radius.circular(4)),
      stroke,
    );
    final chSize = math.min(table.width, table.height) * 0.36;
    for (final pos in [
      Offset(table.center.dx, table.top - chSize * 0.65),
      Offset(table.center.dx, table.bottom + chSize * 0.65),
      Offset(table.left - chSize * 0.65, table.center.dy),
      Offset(table.right + chSize * 0.65, table.center.dy),
    ]) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: pos, width: chSize, height: chSize),
          const Radius.circular(3),
        ),
        stroke,
      );
    }
  }

  static void _drawLSofaAndTable(Canvas c, Rect livingRect) {
    final fill = Paint()..color = Colors.white;
    final stroke = Paint()
      ..color = _outerWall
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    // Vertical arm of L-sofa
    final vert = Rect.fromLTWH(
      livingRect.left + livingRect.width * 0.08,
      livingRect.top + livingRect.height * 0.22,
      livingRect.width * 0.16,
      livingRect.height * 0.44,
    );
    // Horizontal arm of L-sofa
    final horiz = Rect.fromLTWH(
      livingRect.left + livingRect.width * 0.08,
      livingRect.top + livingRect.height * 0.54,
      livingRect.width * 0.54,
      livingRect.height * 0.16,
    );
    c.drawRect(vert, fill);
    c.drawRect(horiz, fill);
    c.drawRect(vert, stroke);
    c.drawRect(horiz, stroke);
    // Coffee table
    final coffee = Rect.fromLTWH(
      livingRect.left + livingRect.width * 0.32,
      livingRect.top + livingRect.height * 0.24,
      livingRect.width * 0.28,
      livingRect.height * 0.18,
    );
    c.drawRect(coffee, fill);
    c.drawRect(coffee, stroke);
  }

  /// 1. Residential Floor 1 (Tipe 45/60 Indonesian House, modeled directly on
  /// `rumah-hikari-l1.png`): Kitchen & Dining (top-left), Ceramic Bathroom
  /// (top-right), Wood-floored Bedroom (mid-left), Open Living Room + Staircase
  /// (mid-right), Carport with Top-View Car (bottom-left), Porch & Steps (bottom-right).
  static void _paintHouseFloor1(Canvas c, Size s) {
    // Zone fills
    final kitchen = _r(s, 0.02, 0.02, 0.54, 0.32);
    final bath = _r(s, 0.54, 0.02, 0.98, 0.27);
    final bedroom = _r(s, 0.02, 0.32, 0.42, 0.57);
    final living = _r(s, 0.42, 0.27, 0.98, 0.57);
    final carport = _r(s, 0.02, 0.57, 0.44, 0.98);
    final porch = _r(s, 0.44, 0.57, 0.98, 0.98);

    c.drawRect(bath, Paint()..color = _wetTile);
    _drawTileGrid(c, bath, step: 20);
    c.drawRect(bedroom, Paint()..color = _woodFloor);
    _drawWoodPlanks(c, bedroom, step: 14);
    c.drawRect(carport, Paint()..color = const Color(0xffF4F2EC));
    c.drawRect(porch, Paint()..color = const Color(0xffF8F6F0));

    // Fixtures & furniture
    _drawLKitchenAndDining(c, kitchen);
    _drawToiletAndSink(c, bath);
    _drawBed(
      c,
      Rect.fromLTWH(
        bedroom.left + bedroom.width * 0.16,
        bedroom.top + bedroom.height * 0.34,
        bedroom.width * 0.62,
        bedroom.height * 0.56,
      ),
    );
    // Wardrobe along top wall of bedroom
    c.drawRect(
      Rect.fromLTWH(
        bedroom.left + bedroom.width * 0.12,
        bedroom.top + 8,
        bedroom.width * 0.68,
        bedroom.height * 0.14,
      ),
      Paint()
        ..color = _outerWall
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    _drawLSofaAndTable(c, living);
    _drawStairs(
      c,
      _r(s, 0.78, 0.28, 0.96, 0.44),
      horizontalSteps: true,
    );

    // Porch steps + terrace deck line
    final deckY = s.height * 0.69;
    c.drawLine(
      Offset(s.width * 0.44, deckY),
      Offset(s.width * 0.98, deckY),
      Paint()
        ..color = _thinLine
        ..strokeWidth = 2.4,
    );
    for (var step = 0; step < 3; step++) {
      c.drawRect(
        Rect.fromLTWH(
          s.width * 0.44,
          deckY + step * 14,
          s.width * 0.22,
          14,
        ),
        Paint()
          ..color = _thinLine
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
    // Dashed divider between carport & front yard
    final dashPaint = Paint()
      ..color = _thinLine
      ..strokeWidth = 2.0;
    for (double y = s.height * 0.58; y < s.height * 0.96; y += 14) {
      c.drawLine(Offset(s.width * 0.44, y), Offset(s.width * 0.44, y + 7), dashPaint);
    }

    // Top-view Car inside carport
    _drawCar(
      c,
      Rect.fromLTWH(
        carport.left + carport.width * 0.16,
        carport.top + carport.height * 0.10,
        carport.width * 0.66,
        carport.height * 0.78,
      ),
    );

    // Interior structural walls (edge-to-edge!)
    _wallLine(c, s, 0.54, 0.02, 0.54, 0.17, structural: true);
    _wallLine(c, s, 0.54, 0.27, 0.98, 0.27, structural: true);
    _wallLine(c, s, 0.02, 0.32, 0.42, 0.32);
    _wallLine(c, s, 0.42, 0.32, 0.42, 0.57);
    _wallLine(c, s, 0.02, 0.57, 0.98, 0.57, structural: true);

    // Door swings & windows
    _drawDoorSwing(
      c,
      Offset(s.width * 0.54, s.height * 0.25),
      s.height * 0.08,
      0,
      -math.pi / 2,
    );
    _drawDoubleDoor(
      c,
      Offset(s.width * 0.82, s.height * 0.57),
      s.width * 0.18,
      true,
    );
    _drawWindow(
      c,
      Offset(s.width * 0.50, s.height * 0.57),
      Offset(s.width * 0.70, s.height * 0.57),
    );
  }

  /// 2. Residential Upper Floor (Lantai 2+): Master Bedroom, 2 Kids Bedrooms,
  /// Ceramic Family Bathroom, Central Family Lounge, Stairwell, Front Balcony.
  static void _paintHouseUpper(Canvas c, Size s) {
    final master = _r(s, 0.02, 0.02, 0.54, 0.38);
    final bath = _r(s, 0.54, 0.02, 0.98, 0.28);
    final kid1 = _r(s, 0.02, 0.38, 0.46, 0.78);
    final lounge = _r(s, 0.46, 0.28, 0.98, 0.78);
    final balcony = _r(s, 0.02, 0.78, 0.98, 0.98);

    c.drawRect(master, Paint()..color = _woodFloor);
    _drawWoodPlanks(c, master, step: 14);
    c.drawRect(kid1, Paint()..color = _sageRoom);
    c.drawRect(bath, Paint()..color = _wetTile);
    _drawTileGrid(c, bath, step: 20);
    c.drawRect(balcony, Paint()..color = const Color(0xffEDF3F0));
    _drawTileGrid(c, balcony, step: 26);

    _drawBed(
      c,
      Rect.fromLTWH(
        master.left + master.width * 0.14,
        master.top + master.height * 0.14,
        master.width * 0.58,
        master.height * 0.58,
      ),
      doubleBed: true,
    );
    _drawBed(
      c,
      Rect.fromLTWH(
        kid1.left + kid1.width * 0.14,
        kid1.top + kid1.height * 0.16,
        kid1.width * 0.48,
        kid1.height * 0.54,
      ),
      doubleBed: false,
    );
    _drawToiletAndSink(c, bath);
    _drawLSofaAndTable(c, lounge);
    _drawStairs(c, _r(s, 0.78, 0.30, 0.96, 0.54), horizontalSteps: true);

    // Walls
    _wallLine(c, s, 0.54, 0.02, 0.54, 0.38);
    _wallLine(c, s, 0.54, 0.28, 0.98, 0.28);
    _wallLine(c, s, 0.02, 0.38, 0.46, 0.38);
    _wallLine(c, s, 0.46, 0.38, 0.46, 0.78);
    _wallLine(c, s, 0.02, 0.78, 0.98, 0.78, structural: true);

    // Sliding glass balcony door + bedroom doors
    _drawWindow(
      c,
      Offset(s.width * 0.54, s.height * 0.78),
      Offset(s.width * 0.88, s.height * 0.78),
    );
    _drawDoorSwing(
      c,
      Offset(s.width * 0.46, s.height * 0.44),
      s.width * 0.10,
      math.pi / 2,
      math.pi / 2,
    );
    _drawDoorSwing(
      c,
      Offset(s.width * 0.54, s.height * 0.26),
      s.width * 0.09,
      0,
      -math.pi / 2,
    );
  }

  /// 3. Indonesian Boarding House (Kost): 1.5m central corridor, 6 contiguous
  /// bedrooms (3 left + 3 right) each with bed, desk & swing door, shared
  /// kitchen + staircase at top.
  static void _paintBoardingHouse(Canvas c, Size s) {
    // Top service row: Shared Kitchen (left) + Staircase (right)
    final kitchen = _r(s, 0.02, 0.02, 0.42, 0.22);
    final stair = _r(s, 0.62, 0.02, 0.98, 0.22);
    c.drawRect(kitchen, Paint()..color = _serviceSand);
    _drawLKitchenAndDining(c, kitchen);
    _drawStairs(c, stair, horizontalSteps: false);
    _wallLine(c, s, 0.02, 0.22, 0.42, 0.22);
    _wallLine(c, s, 0.62, 0.22, 0.98, 0.22);

    // Central corridor spine
    c.drawRect(_r(s, 0.42, 0.02, 0.58, 0.98), Paint()..color = _creamHall);

    // 3 rows x 2 sides contiguous kost rooms
    const rowSplits = [0.22, 0.47, 0.72, 0.98];
    for (var r = 0; r < 3; r++) {
      final v0 = rowSplits[r];
      final v1 = rowSplits[r + 1];
      final leftRoom = _r(s, 0.02, v0, 0.42, v1);
      final rightRoom = _r(s, 0.58, v0, 0.98, v1);
      c.drawRect(leftRoom, Paint()..color = _sageRoom);
      c.drawRect(rightRoom, Paint()..color = _sageRoom);
      _drawBed(
        c,
        Rect.fromLTWH(
          leftRoom.left + 14,
          leftRoom.top + 16,
          leftRoom.width * 0.46,
          leftRoom.height * 0.62,
        ),
        doubleBed: false,
      );
      _drawBed(
        c,
        Rect.fromLTWH(
          rightRoom.right - rightRoom.width * 0.46 - 14,
          rightRoom.top + 16,
          rightRoom.width * 0.46,
          rightRoom.height * 0.62,
        ),
        doubleBed: false,
      );
      // Partition walls
      _wallLine(c, s, 0.02, v1, 0.42, v1);
      _wallLine(c, s, 0.58, v1, 0.98, v1);
      // Corridor doors
      _drawDoorSwing(
        c,
        Offset(s.width * 0.42, s.height * (v0 + 0.12)),
        s.width * 0.07,
        math.pi,
        math.pi / 2,
      );
      _drawDoorSwing(
        c,
        Offset(s.width * 0.58, s.height * (v0 + 0.12)),
        s.width * 0.07,
        0,
        -math.pi / 2,
      );
    }
    _wallLine(c, s, 0.42, 0.02, 0.42, 0.98);
    _wallLine(c, s, 0.58, 0.02, 0.58, 0.98);
  }

  /// 4. Campus Double-Loaded Corridor (`tower2-l7.png` & `tower2-l10.png` style):
  /// Automatically aligns along the longer OSM axis, with edge-to-edge rooms,
  /// central circulation corridor, lecture rows / office desks, Men/Women
  /// restrooms, elevator core, and hatched emergency stairs!
  static void _paintCampusCorridor(
    Canvas c,
    Size s,
    BuildingFootprint fp, {
    required bool isOffice,
  }) {
    final vertical = fp.lengthM >= fp.widthM;
    final bays = isOffice ? 5 : 3;

    if (vertical) {
      const cL = 0.39;
      const cR = 0.61;
      // Top core: Restroom (left) + Stairs/Lift (right)
      final wcTop = _r(s, 0.02, 0.02, cL, 0.17);
      final stTop = _r(s, cR, 0.02, 0.98, 0.10);
      final liftTop = _r(s, cR, 0.10, 0.98, 0.17);
      c.drawRect(wcTop, Paint()..color = _wetTile);
      _drawTileGrid(c, wcTop, step: 18);
      _drawStairs(c, stTop, horizontalSteps: false);
      c.drawRect(liftTop, Paint()..color = _serviceSand);
      _drawLiftSymbol(c, liftTop);

      // Bottom core: Lift/Pantry (left) + Stairs (right)
      final liftBot = _r(s, 0.02, 0.83, cL, 0.90);
      final stBot = _r(s, 0.02, 0.90, cL, 0.98);
      final rightBot = _r(s, cR, 0.83, 0.98, 0.98);
      c.drawRect(liftBot, Paint()..color = _serviceSand);
      _drawLiftSymbol(c, liftBot);
      _drawStairs(c, stBot, horizontalSteps: false);
      c.drawRect(rightBot, Paint()..color = isOffice ? _serviceSand : _sageRoom);

      // Room bays along both sides of corridor (0.17 .. 0.83)
      const startV = 0.17;
      const endV = 0.83;
      final stepV = (endV - startV) / bays;
      for (var i = 0; i < bays; i++) {
        final v0 = startV + i * stepV;
        final v1 = v0 + stepV;
        final leftR = _r(s, 0.02, v0, cL, v1);
        final rightR = _r(s, cR, v0, 0.98, v1);
        c.drawRect(leftR, Paint()..color = _sageRoom);
        c.drawRect(rightR, Paint()..color = _sageRoom);
        _drawAcademicDesks(c, leftR, isOffice: isOffice);
        _drawAcademicDesks(c, rightR, isOffice: isOffice);
        _wallLine(c, s, 0.02, v0, cL, v0);
        _wallLine(c, s, cR, v0, 0.98, v0);
        _drawDoorSwing(
          c,
          Offset(s.width * cL, s.height * (v0 + stepV * 0.25)),
          s.width * 0.055,
          math.pi,
          math.pi / 2,
        );
        _drawDoorSwing(
          c,
          Offset(s.width * cR, s.height * (v0 + stepV * 0.25)),
          s.width * 0.055,
          0,
          -math.pi / 2,
        );
      }
      _wallLine(c, s, 0.02, endV, cL, endV);
      _wallLine(c, s, cR, endV, 0.98, endV);
      _wallLine(c, s, cL, 0.02, cL, 0.98);
      _wallLine(c, s, cR, 0.02, cR, 0.98);
    } else {
      const cT = 0.39;
      const cB = 0.61;
      // Left core: Restroom (top) + Stairs (bottom)
      final wcL = _r(s, 0.02, 0.02, 0.17, cT);
      final stL = _r(s, 0.02, cB, 0.17, 0.98);
      c.drawRect(wcL, Paint()..color = _wetTile);
      _drawTileGrid(c, wcL, step: 18);
      _drawStairs(c, stL, horizontalSteps: true);

      // Right core: Lift (top) + Stairs/Pantry (bottom)
      final liftR = _r(s, 0.83, 0.02, 0.98, cT);
      final stR = _r(s, 0.83, cB, 0.98, 0.98);
      c.drawRect(liftR, Paint()..color = _serviceSand);
      _drawLiftSymbol(c, liftR);
      _drawStairs(c, stR, horizontalSteps: true);

      const startU = 0.17;
      const endU = 0.83;
      final stepU = (endU - startU) / bays;
      for (var i = 0; i < bays; i++) {
        final u0 = startU + i * stepU;
        final u1 = u0 + stepU;
        final topR = _r(s, u0, 0.02, u1, cT);
        final botR = _r(s, u0, cB, u1, 0.98);
        c.drawRect(topR, Paint()..color = _sageRoom);
        c.drawRect(botR, Paint()..color = _sageRoom);
        _drawAcademicDesks(c, topR, isOffice: isOffice);
        _drawAcademicDesks(c, botR, isOffice: isOffice);
        _wallLine(c, s, u0, 0.02, u0, cT);
        _wallLine(c, s, u0, cB, u0, 0.98);
        _drawDoorSwing(
          c,
          Offset(s.width * (u0 + stepU * 0.25), s.height * cT),
          s.height * 0.055,
          -math.pi / 2,
          math.pi / 2,
        );
        _drawDoorSwing(
          c,
          Offset(s.width * (u0 + stepU * 0.25), s.height * cB),
          s.height * 0.055,
          math.pi / 2,
          -math.pi / 2,
        );
      }
      _wallLine(c, s, endU, 0.02, endU, cT);
      _wallLine(c, s, endU, cB, endU, 0.98);
      _wallLine(c, s, 0.02, cT, 0.98, cT);
      _wallLine(c, s, 0.02, cB, 0.98, cB);
    }
  }

  static void _drawLiftSymbol(Canvas c, Rect r) {
    final p = Paint()
      ..color = const Color(0xff9E7D3C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    final box = r.deflate(math.min(r.width, r.height) * 0.16);
    c.drawRect(box, p);
    c.drawLine(box.topLeft, box.bottomRight, p);
    c.drawLine(box.topRight, box.bottomLeft, p);
  }

  static void _drawAcademicDesks(Canvas c, Rect r, {required bool isOffice}) {
    final desk = Paint()
      ..color = const Color(0xffB9CEC3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final inner = r.deflate(math.min(r.width, r.height) * 0.18);
    if (inner.width <= 12 || inner.height <= 12) return;
    if (isOffice) {
      c.drawRect(
        Rect.fromLTWH(inner.left, inner.top, inner.width * 0.52, inner.height * 0.28),
        desk,
      );
      c.drawCircle(
        Offset(inner.left + inner.width * 0.26, inner.top + inner.height * 0.44),
        math.min(inner.width, inner.height) * 0.10,
        desk,
      );
    } else {
      for (var row = 0; row < 3; row++) {
        final y = inner.top + inner.height * (0.18 + row * 0.28);
        c.drawRect(
          Rect.fromLTWH(inner.left, y, inner.width * 0.42, inner.height * 0.12),
          desk,
        );
        c.drawRect(
          Rect.fromLTWH(
            inner.left + inner.width * 0.54,
            y,
            inner.width * 0.42,
            inner.height * 0.12,
          ),
          desk,
        );
      }
    }
  }

  /// 5. Wing L & Atrium U architectural plates (continuous wings + service core)
  static void _paintWingLayout(Canvas c, Size s, {required bool isUShape}) {
    // Left vertical wing rooms
    for (var i = 0; i < 3; i++) {
      final v0 = 0.02 + i * 0.24;
      final r = _r(s, 0.02, v0, 0.28, v0 + 0.24);
      c.drawRect(r, Paint()..color = _sageRoom);
      _drawAcademicDesks(c, r, isOffice: false);
      _wallLine(c, s, 0.02, v0 + 0.24, 0.28, v0 + 0.24);
    }
    _wallLine(c, s, 0.28, 0.02, 0.28, 0.74);

    // Bottom horizontal wing rooms
    for (var i = 0; i < 2; i++) {
      final u0 = 0.40 + i * 0.28;
      final r = _r(s, u0, 0.74, u0 + 0.28, 0.98);
      c.drawRect(r, Paint()..color = _sageRoom);
      _drawAcademicDesks(c, r, isOffice: false);
      _wallLine(c, s, u0, 0.74, u0, 0.98);
    }
    _wallLine(c, s, 0.40, 0.74, 0.98, 0.74);

    // Optional right vertical wing for U-shape
    if (isUShape) {
      for (var i = 0; i < 2; i++) {
        final v0 = 0.02 + i * 0.30;
        final r = _r(s, 0.72, v0, 0.98, v0 + 0.30);
        c.drawRect(r, Paint()..color = _sageRoom);
        _drawAcademicDesks(c, r, isOffice: false);
        _wallLine(c, s, 0.72, v0 + 0.30, 0.98, v0 + 0.30);
      }
      _wallLine(c, s, 0.72, 0.02, 0.72, 0.62);
    }

    // Corner core: Stairs, Lift, Restroom
    _drawStairs(c, _r(s, 0.02, 0.74, 0.22, 0.98), horizontalSteps: true);
    final lift = _r(s, 0.22, 0.80, 0.40, 0.98);
    c.drawRect(lift, Paint()..color = _serviceSand);
    _drawLiftSymbol(c, lift);
    final wc = _r(s, 0.28, 0.56, 0.42, 0.74);
    c.drawRect(wc, Paint()..color = _wetTile);
    _drawTileGrid(c, wc, step: 16);
  }

  /// 6. Lab & Auditorium architectural plate
  static void _paintLabAuditorium(Canvas c, Size s) {
    final mainHall = _r(s, 0.02, 0.02, 0.66, 0.74);
    final prep = _r(s, 0.66, 0.02, 0.98, 0.68);
    final wc = _r(s, 0.02, 0.74, 0.34, 0.98);
    final lift = _r(s, 0.54, 0.74, 0.72, 0.98);
    final stair = _r(s, 0.72, 0.74, 0.98, 0.98);

    c.drawRect(mainHall, Paint()..color = _sageRoom);
    c.drawRect(prep, Paint()..color = const Color(0xffEFECE2));
    c.drawRect(wc, Paint()..color = _wetTile);
    _drawTileGrid(c, wc, step: 18);
    c.drawRect(lift, Paint()..color = _serviceSand);
    _drawLiftSymbol(c, lift);
    _drawStairs(c, stair, horizontalSteps: true);

    // Podium / Screen at top of auditorium + lab benches / seating rows
    final stage = Rect.fromLTWH(
      mainHall.left + mainHall.width * 0.16,
      mainHall.top + 16,
      mainHall.width * 0.68,
      mainHall.height * 0.10,
    );
    c.drawRect(stage, Paint()..color = const Color(0xffCBDCD3));
    c.drawRect(
      stage,
      Paint()
        ..color = _outerWall
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    final benchPaint = Paint()
      ..color = _thinLine
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    for (var row = 0; row < 5; row++) {
      final y = mainHall.top + mainHall.height * (0.26 + row * 0.12);
      c.drawRect(
        Rect.fromLTWH(mainHall.left + 28, y, mainHall.width * 0.36, 16),
        benchPaint,
      );
      c.drawRect(
        Rect.fromLTWH(
          mainHall.left + mainHall.width * 0.52,
          y,
          mainHall.width * 0.38,
          16,
        ),
        benchPaint,
      );
    }

    _wallLine(c, s, 0.66, 0.02, 0.66, 0.74);
    _wallLine(c, s, 0.02, 0.74, 0.98, 0.74);
    _drawDoubleDoor(
      c,
      Offset(s.width * 0.44, s.height * 0.74),
      s.width * 0.14,
      true,
    );
  }
}
