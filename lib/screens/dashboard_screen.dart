// lib/screens/dashboard_screen.dart
//
// ✨ NVIQ Fleet Dashboard — v9 (User-Owned Vehicles Only + Clean Blank State)
//
// ✅ KEY FIXES vs previous versions:
//   - NEW USERS see a blank state — no pre-loaded / demo vehicles
//   - Vehicles are ONLY shown if added by the current authenticated user
//   - FleetProvider must filter by currentUser.uid (see note below)
//   - All v8 dark/light theme styling preserved exactly
//   - Stat bar, search, cards, bottom sheets all theme-aware
//   - Status/alert colors remain fixed (green/orange/red/purple)
//
// ⚠️  IMPORTANT — To ensure only THIS user's vehicles appear:
//     In FleetProvider.refreshVehicles(), filter your Firestore query like:
//
//       FirebaseFirestore.instance
//         .collection('vehicles')
//         .where('ownerId', isEqualTo: FirebaseAuth.instance.currentUser!.uid)
//         .snapshots()
//
//     And when registering a vehicle, set:
//       vehicle.copyWith(ownerId: FirebaseAuth.instance.currentUser!.uid)
//
//     This guarantees no cross-user data leakage.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../providers/app_settings_provider.dart';
import '../providers/fleet_provider.dart';
import '../models/vehicle_model.dart';
import '../services/export_service.dart';
import '../services/location_service.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'live_tracking_screen.dart' hide AppColors;
import 'trip_history_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// STATUS / ALERT COLOURS  (never change with theme — they represent vehicle state)
// ─────────────────────────────────────────────────────────────────────────────
const _kPurple = Color(0xff7c5ff5);
const _kGreen  = Color(0xff00e5a0);
const _kOrange = Color(0xffffb547);
const _kRed    = Color(0xffff4f6a);

// ═════════════════════════════════════════════════════════════════════════════
// ASSET MAP
// ═════════════════════════════════════════════════════════════════════════════
const _kVehicleAssets = <String, String>{
  'car':       'assets/images/car2.png',
  'truck':     'assets/images/truck.png',
  'bike':      'assets/images/motorcycle.png',
  'auto':      'assets/images/rikshaw.png',
  'bus':       'assets/images/bus.png',
  'van':       'assets/images/van.png',
  'ambulance': 'assets/images/ambulance.png',
  'tractor':   'assets/images/tractor.png',
};

// ═════════════════════════════════════════════════════════════════════════════
// TYPE COLORS
// ═════════════════════════════════════════════════════════════════════════════
Color vehicleTypeColor(String type) => switch (type) {
  'truck'     => const Color(0xffffb547),
  'bike'      => const Color(0xff00e5a0),
  'auto'      => const Color(0xffa78bfa),
  'bus'       => const Color(0xffff4f6a),
  'van'       => const Color(0xff06d6c8),
  'ambulance' => const Color(0xffff4f6a),
  'tractor'   => const Color(0xffb5e550),
  _           => const Color(0xff4f8ef7),
};

// ═════════════════════════════════════════════════════════════════════════════
// VEHICLE IMAGE WIDGET
// ═════════════════════════════════════════════════════════════════════════════
class VehicleImageWidget extends StatelessWidget {
  final String type;
  final Color  color;
  final double size;
  final bool   active;
  final bool   showGlow;

  const VehicleImageWidget({
    super.key,
    required this.type,
    required this.color,
    this.size     = 64,
    this.active   = false,
    this.showGlow = true,
  });

  String? get _assetPath => _kVehicleAssets[type];

  @override
  Widget build(BuildContext context) {
    final path = _assetPath;

    Widget iconWidget;
    if (path != null) {
      iconWidget = Image.asset(
        path,
        width:  size,
        height: size,
        fit:    BoxFit.contain,
        errorBuilder: (_, __, ___) => _painterFallback(),
      );
    } else {
      iconWidget = _painterFallback();
    }

    if (!showGlow) return iconWidget;

    return SizedBox(
      width:  size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        if (active)
          Container(
            width:  size * 0.92,
            height: size * 0.92,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color:      color.withOpacity(0.40),
                  blurRadius: 18,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
        iconWidget,
      ]),
    );
  }

  Widget _painterFallback() => CustomPaint(
    size:    Size(size, size),
    painter: VehicleIconPainter(
      type:      type,
      bodyColor: color,
      active:    active,
    ),
  );
}

// ═════════════════════════════════════════════════════════════════════════════
// VEHICLE ICON PAINTER (Fallback)
// ═════════════════════════════════════════════════════════════════════════════
class VehicleIconPainter extends CustomPainter {
  final String type;
  final Color  bodyColor;
  final bool   active;
  final double heading;

  const VehicleIconPainter({
    required this.type,
    required this.bodyColor,
    this.active  = false,
    this.heading = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width  / 2;
    final cy = size.height / 2;

    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(heading * math.pi / 180);
    canvas.translate(-cx, -cy);

    switch (type) {
      case 'truck':     _drawTruck(canvas, size);     break;
      case 'bike':      _drawBike(canvas, size);      break;
      case 'auto':      _drawAuto(canvas, size);      break;
      case 'bus':       _drawBus(canvas, size);       break;
      case 'van':       _drawVan(canvas, size);       break;
      case 'ambulance': _drawAmbulance(canvas, size); break;
      case 'tractor':   _drawTractor(canvas, size);   break;
      default:          _drawCar(canvas, size);       break;
    }
    canvas.restore();

    if (active) {
      canvas.drawCircle(Offset(cx, cy), size.width * 0.46,
          Paint()
            ..color       = bodyColor.withOpacity(0.55)
            ..style       = PaintingStyle.stroke
            ..strokeWidth = 2.0);
    }
  }

  Paint _bodyPaint(Size s) => Paint()
    ..shader = ui.Gradient.linear(
      Offset(s.width / 2, 0), Offset(s.width / 2, s.height),
      [
        Color.lerp(bodyColor, Colors.white, 0.30)!,
        bodyColor,
        bodyColor.withOpacity(0.80),
      ],
      [0.0, 0.5, 1.0],
    );

  Paint get _outlinePaint => Paint()
    ..color       = Colors.white.withOpacity(0.22)
    ..style       = PaintingStyle.stroke
    ..strokeWidth = 0.8;

  Paint get _glassPaint  => Paint()..color = Colors.white.withOpacity(0.38);
  Paint get _shadowPaint => Paint()
    ..color      = Colors.black.withOpacity(0.30)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

  void _headlamp(Canvas c, Offset pos, double r) {
    c.drawCircle(pos, r, Paint()..color = Colors.white..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
    c.drawCircle(pos, r * 0.55, Paint()..color = Colors.white);
  }

  void _taillamp(Canvas c, Offset pos, double r) {
    c.drawCircle(pos, r, Paint()..color = const Color(0xffff4f6a).withOpacity(0.90));
  }

  void _drawCar(Canvas canvas, Size s) {
    final cx = s.width / 2;
    final bW = s.width * 0.38; final bH = s.height * 0.62;
    final bL = cx - bW / 2;   final bT = s.height / 2 - bH / 2 - s.height * 0.02;
    final bR = bL + bW;       final bB = bT + bH;
    final rad = s.width * 0.09;
    canvas.drawCircle(Offset(cx, bT + bH * 0.55 + 3), bW * 0.55, _shadowPaint);
    final body = Path()
      ..moveTo(bL + s.width * 0.04, bT)..lineTo(bR - s.width * 0.04, bT)
      ..quadraticBezierTo(bR, bT, bR, bT + rad)..lineTo(bR, bB - rad)
      ..quadraticBezierTo(bR, bB, bR - rad, bB)..lineTo(bL + rad, bB)
      ..quadraticBezierTo(bL, bB, bL, bB - rad)..lineTo(bL, bT + rad)
      ..quadraticBezierTo(bL, bT, bL + s.width * 0.04, bT)..close();
    canvas.drawPath(body, _bodyPaint(s)); canvas.drawPath(body, _outlinePaint);
    canvas.drawRRect(RRect.fromLTRBR(bL+s.width*.06, bT+s.height*.07, bR-s.width*.06, bT+s.height*.21, Radius.circular(s.width*.04)), _glassPaint);
    canvas.drawRRect(RRect.fromLTRBR(bL+s.width*.07, bB-s.height*.21, bR-s.width*.07, bB-s.height*.08, Radius.circular(s.width*.03)), Paint()..color = Colors.white.withOpacity(0.18));
    canvas.drawRRect(RRect.fromLTRBR(bL+s.width*.10, bT+s.height*.24, bR-s.width*.10, bB-s.height*.24, Radius.circular(s.width*.04)), Paint()..color = Colors.white.withOpacity(0.09));
    final lr = s.width * 0.035;
    _headlamp(canvas, Offset(bL+s.width*.05, bT+s.height*.04), lr);
    _headlamp(canvas, Offset(bR-s.width*.05, bT+s.height*.04), lr);
    _taillamp(canvas, Offset(bL+s.width*.05, bB-s.height*.04), lr*.8);
    _taillamp(canvas, Offset(bR-s.width*.05, bB-s.height*.04), lr*.8);
    canvas.drawPath(Path()..moveTo(cx, bT-s.height*.07)..lineTo(cx-s.width*.09, bT-s.height*.01)..lineTo(cx, bT+s.height*.04)..lineTo(cx+s.width*.09, bT-s.height*.01)..close(), Paint()..color = Colors.white.withOpacity(0.85));
  }

  void _drawTruck(Canvas canvas, Size s) {
    final cx = s.width / 2;
    final cabW=s.width*.42; final cabH=s.height*.30;
    final cabL=cx-cabW/2;   final cabT=s.height*.06;
    final cabR=cabL+cabW;   final cabB=cabT+cabH;
    final trW=s.width*.46;  final trH=s.height*.54;
    final trL=cx-trW/2;     final trT=cabB+s.height*.02;
    final trR=trL+trW;      final trB=trT+trH;
    final rad=s.width*.07;
    canvas.drawCircle(Offset(cx, trT+trH*.5), trW*.55, _shadowPaint);
    canvas.drawRRect(RRect.fromLTRBR(trL,trT,trR,trB,Radius.circular(rad*.5)), _bodyPaint(s));
    canvas.drawRRect(RRect.fromLTRBR(trL,trT,trR,trB,Radius.circular(rad*.5)), _outlinePaint);
    for (int i=1;i<=2;i++){final y=trT+(trH/3)*i;canvas.drawLine(Offset(trL+4,y),Offset(trR-4,y),Paint()..color=Colors.white.withOpacity(0.12)..strokeWidth=1);}
    canvas.drawRRect(RRect.fromLTRBR(cabL,cabT,cabR,cabB,Radius.circular(rad)), Paint()..shader=ui.Gradient.linear(Offset(cx,cabT),Offset(cx,cabB),[Color.lerp(bodyColor,Colors.white,.50)!,bodyColor]));
    canvas.drawRRect(RRect.fromLTRBR(cabL,cabT,cabR,cabB,Radius.circular(rad)), _outlinePaint);
    canvas.drawRRect(RRect.fromLTRBR(cabL+s.width*.06,cabT+s.height*.03,cabR-s.width*.06,cabT+s.height*.14,Radius.circular(4)), _glassPaint);
    final lr=s.width*.034;
    _headlamp(canvas, Offset(cabL+s.width*.05, cabT+s.height*.03), lr);
    _headlamp(canvas, Offset(cabR-s.width*.05, cabT+s.height*.03), lr);
    _taillamp(canvas, Offset(trL+s.width*.05, trB-s.height*.03), lr*.8);
    _taillamp(canvas, Offset(trR-s.width*.05, trB-s.height*.03), lr*.8);
    canvas.drawPath(Path()..moveTo(cx,cabT-s.height*.06)..lineTo(cx-s.width*.09,cabT)..lineTo(cx,cabT+s.height*.04)..lineTo(cx+s.width*.09,cabT)..close(), Paint()..color=Colors.white.withOpacity(0.85));
  }

  void _drawBike(Canvas canvas, Size s) {
    final cx=s.width/2; final cy=s.height/2;
    canvas.drawCircle(Offset(cx,cy+2), s.width*.20, _shadowPaint);
    final bW=s.width*.22; final bH=s.height*.58;
    final bL=cx-bW/2;    final bT=cy-bH/2-s.height*.03;
    final bR=bL+bW;      final bB=bT+bH;
    canvas.drawRRect(RRect.fromLTRBR(bL,bT,bR,bB,Radius.circular(s.width*.08)), _bodyPaint(s));
    canvas.drawRRect(RRect.fromLTRBR(bL,bT,bR,bB,Radius.circular(s.width*.08)), _outlinePaint);
    canvas.drawOval(Rect.fromCenter(center:Offset(cx,bT+s.height*.10),width:s.width*.20,height:s.height*.10), Paint()..color=Colors.black.withOpacity(0.50));
    canvas.drawOval(Rect.fromCenter(center:Offset(cx,bB-s.height*.10),width:s.width*.22,height:s.height*.11), Paint()..color=Colors.black.withOpacity(0.50));
    canvas.drawOval(Rect.fromCenter(center:Offset(cx,cy-s.height*.04),width:s.width*.18,height:s.height*.22), Paint()..color=Colors.black.withOpacity(0.35));
    canvas.drawCircle(Offset(cx,cy-s.height*.13), s.width*.07, Paint()..color=bodyColor.withOpacity(0.85));
    _headlamp(canvas, Offset(cx,bT+s.height*.01), s.width*.04);
    canvas.drawPath(Path()..moveTo(cx,bT-s.height*.06)..lineTo(cx-s.width*.07,bT-s.height*.01)..lineTo(cx,bT+s.height*.04)..lineTo(cx+s.width*.07,bT-s.height*.01)..close(), Paint()..color=Colors.white.withOpacity(0.85));
  }

  void _drawAuto(Canvas canvas, Size s) {
    final cx=s.width/2;
    canvas.drawCircle(Offset(cx,s.height/2+2), s.width*.35, _shadowPaint);
    final path=Path()
      ..moveTo(cx,s.height*.10)..lineTo(cx+s.width*.32,s.height*.36)
      ..lineTo(cx+s.width*.40,s.height*.70)..lineTo(cx-s.width*.40,s.height*.70)
      ..lineTo(cx-s.width*.32,s.height*.36)..close();
    canvas.drawPath(path,_bodyPaint(s)); canvas.drawPath(path,_outlinePaint);
    canvas.drawPath(Path()..moveTo(cx,s.height*.15)..lineTo(cx+s.width*.24,s.height*.33)..lineTo(cx-s.width*.24,s.height*.33)..close(), _glassPaint);
    canvas.drawRRect(RRect.fromLTRBR(cx-s.width*.28,s.height*.46,cx+s.width*.28,s.height*.64,Radius.circular(4)), Paint()..color=Colors.white.withOpacity(0.18));
    final wW=s.width*.14; final wH=s.height*.09;
    canvas.drawOval(Rect.fromCenter(center:Offset(cx,s.height*.11),width:wW*.8,height:wH*.8), Paint()..color=Colors.black.withOpacity(0.55));
    canvas.drawOval(Rect.fromCenter(center:Offset(cx-s.width*.38,s.height*.68),width:wW,height:wH), Paint()..color=Colors.black.withOpacity(0.55));
    canvas.drawOval(Rect.fromCenter(center:Offset(cx+s.width*.38,s.height*.68),width:wW,height:wH), Paint()..color=Colors.black.withOpacity(0.55));
    _headlamp(canvas, Offset(cx,s.height*.10), s.width*.04);
    canvas.drawPath(Path()..moveTo(cx,s.height*.03)..lineTo(cx-s.width*.08,s.height*.10)..lineTo(cx,s.height*.14)..lineTo(cx+s.width*.08,s.height*.10)..close(), Paint()..color=Colors.white.withOpacity(0.85));
  }

  void _drawBus(Canvas canvas, Size s) {
    final cx=s.width/2; final bW=s.width*.52; final bH=s.height*.70;
    final bL=cx-bW/2;   final bT=s.height*.06; final bR=bL+bW; final bB=bT+bH;
    canvas.drawCircle(Offset(cx,bT+bH*.5), bW*.55, _shadowPaint);
    canvas.drawRRect(RRect.fromLTRBR(bL,bT,bR,bB,Radius.circular(s.width*.06)), _bodyPaint(s));
    canvas.drawRRect(RRect.fromLTRBR(bL,bT,bR,bB,Radius.circular(s.width*.06)), _outlinePaint);
    canvas.drawRRect(RRect.fromLTRBR(bL+s.width*.05,bT+s.height*.03,bR-s.width*.05,bT+s.height*.14,Radius.circular(3)), _glassPaint);
    for(int i=0;i<3;i++){final wT=bT+s.height*.20+i*(s.height*.14);final wB=wT+s.height*.10;
      canvas.drawRRect(RRect.fromLTRBR(bL+s.width*.03,wT,bL+s.width*.12,wB,Radius.circular(2)), Paint()..color=Colors.white.withOpacity(0.22));
      canvas.drawRRect(RRect.fromLTRBR(bR-s.width*.12,wT,bR-s.width*.03,wB,Radius.circular(2)), Paint()..color=Colors.white.withOpacity(0.22));}
    canvas.drawRRect(RRect.fromLTRBR(bL+s.width*.08,bB-s.height*.12,bR-s.width*.08,bB-s.height*.04,Radius.circular(3)), Paint()..color=Colors.white.withOpacity(0.16));
    final lr=s.width*.040;
    _headlamp(canvas,Offset(bL+s.width*.07,bT+s.height*.03),lr);
    _headlamp(canvas,Offset(bR-s.width*.07,bT+s.height*.03),lr);
    _taillamp(canvas,Offset(bL+s.width*.06,bB-s.height*.03),lr*.8);
    _taillamp(canvas,Offset(bR-s.width*.06,bB-s.height*.03),lr*.8);
    canvas.drawPath(Path()..moveTo(cx,bT-s.height*.06)..lineTo(cx-s.width*.10,bT)..lineTo(cx,bT+s.height*.04)..lineTo(cx+s.width*.10,bT)..close(), Paint()..color=Colors.white.withOpacity(0.85));
  }

  void _drawVan(Canvas canvas, Size s) {
    final cx=s.width/2; final bW=s.width*.44; final bH=s.height*.65;
    final bL=cx-bW/2;   final bT=s.height*.07; final bR=bL+bW; final bB=bT+bH;
    canvas.drawCircle(Offset(cx,bT+bH*.5), bW*.52, _shadowPaint);
    canvas.drawRRect(RRect.fromLTRBR(bL,bT,bR,bB,Radius.circular(s.width*.08)), _bodyPaint(s));
    canvas.drawRRect(RRect.fromLTRBR(bL,bT,bR,bB,Radius.circular(s.width*.08)), _outlinePaint);
    canvas.drawRRect(RRect.fromLTRBR(bL+s.width*.06,bT+s.height*.04,bR-s.width*.06,bT+s.height*.18,Radius.circular(4)), _glassPaint);
    for(int i=0;i<2;i++){final wT=bT+s.height*.22+i*(s.height*.16);final wB=wT+s.height*.12;
      canvas.drawRRect(RRect.fromLTRBR(bL+s.width*.03,wT,bL+s.width*.14,wB,Radius.circular(3)), Paint()..color=Colors.white.withOpacity(0.20));
      canvas.drawRRect(RRect.fromLTRBR(bR-s.width*.14,wT,bR-s.width*.03,wB,Radius.circular(3)), Paint()..color=Colors.white.withOpacity(0.20));}
    canvas.drawRRect(RRect.fromLTRBR(bL+s.width*.08,bB-s.height*.14,bR-s.width*.08,bB-s.height*.05,Radius.circular(3)), Paint()..color=Colors.white.withOpacity(0.16));
    final lr=s.width*.036;
    _headlamp(canvas,Offset(bL+s.width*.06,bT+s.height*.04),lr);
    _headlamp(canvas,Offset(bR-s.width*.06,bT+s.height*.04),lr);
    _taillamp(canvas,Offset(bL+s.width*.05,bB-s.height*.03),lr*.8);
    _taillamp(canvas,Offset(bR-s.width*.05,bB-s.height*.03),lr*.8);
    canvas.drawPath(Path()..moveTo(cx,bT-s.height*.06)..lineTo(cx-s.width*.09,bT-s.height*.01)..lineTo(cx,bT+s.height*.04)..lineTo(cx+s.width*.09,bT-s.height*.01)..close(), Paint()..color=Colors.white.withOpacity(0.85));
  }

  void _drawAmbulance(Canvas canvas, Size s) {
    _drawVan(canvas, s);
    final cx=s.width/2; final bH=s.height*.65;
    final bT=s.height*.07;
    final crossCx=cx; final crossCy=bT+bH*.48;
    final arm=s.width*.09; final thick=s.width*.055;
    canvas.drawRect(Rect.fromCenter(center:Offset(crossCx,crossCy),width:arm*2,height:thick), Paint()..color=Colors.white.withOpacity(0.90));
    canvas.drawRect(Rect.fromCenter(center:Offset(crossCx,crossCy),width:thick,height:arm*2), Paint()..color=Colors.white.withOpacity(0.90));
  }

  void _drawTractor(Canvas canvas, Size s) {
    final cx=s.width/2; final cy=s.height/2;
    canvas.drawCircle(Offset(cx,cy+2), s.width*.38, _shadowPaint);
    final rearWR=s.width*.22; final rearCY=cy+s.height*.14;
    canvas.drawCircle(Offset(cx-s.width*.32,rearCY),rearWR,Paint()..color=Colors.black.withOpacity(0.65));
    canvas.drawCircle(Offset(cx-s.width*.32,rearCY),rearWR*.60,Paint()..color=Colors.grey.shade800);
    canvas.drawCircle(Offset(cx+s.width*.32,rearCY),rearWR,Paint()..color=Colors.black.withOpacity(0.65));
    canvas.drawCircle(Offset(cx+s.width*.32,rearCY),rearWR*.60,Paint()..color=Colors.grey.shade800);
    final frontWR=s.width*.12; final frontCY=cy-s.height*.26;
    canvas.drawCircle(Offset(cx-s.width*.16,frontCY),frontWR,Paint()..color=Colors.black.withOpacity(0.60));
    canvas.drawCircle(Offset(cx+s.width*.16,frontCY),frontWR,Paint()..color=Colors.black.withOpacity(0.60));
    final engW=s.width*.30; final engH=s.height*.26;
    final engL=cx-engW/2;   final engT=cy-s.height*.38;
    canvas.drawRRect(RRect.fromLTRBR(engL,engT,engL+engW,engT+engH,Radius.circular(s.width*.06)), Paint()..shader=ui.Gradient.linear(Offset(cx,engT),Offset(cx,engT+engH),[Color.lerp(bodyColor,Colors.white,.40)!,bodyColor]));
    canvas.drawRRect(RRect.fromLTRBR(engL,engT,engL+engW,engT+engH,Radius.circular(s.width*.06)), _outlinePaint);
    final cabW=s.width*.38; final cabH=s.height*.28;
    final cabL=cx-cabW/2;   final cabT=engT+engH+s.height*.01;
    canvas.drawRRect(RRect.fromLTRBR(cabL,cabT,cabL+cabW,cabT+cabH,Radius.circular(s.width*.05)), Paint()..color=bodyColor.withOpacity(0.80));
    canvas.drawRRect(RRect.fromLTRBR(cabL,cabT,cabL+cabW,cabT+cabH,Radius.circular(s.width*.05)), _outlinePaint);
    canvas.drawRRect(RRect.fromLTRBR(cabL+s.width*.05,cabT+s.height*.03,cabL+cabW-s.width*.05,cabT+cabH-s.height*.05,Radius.circular(3)), _glassPaint);
    _headlamp(canvas,Offset(engL+s.width*.05,engT+s.height*.03),s.width*.035);
    _headlamp(canvas,Offset(engL+engW-s.width*.05,engT+s.height*.03),s.width*.035);
    canvas.drawPath(Path()..moveTo(cx,engT-s.height*.06)..lineTo(cx-s.width*.08,engT-s.height*.01)..lineTo(cx,engT+s.height*.04)..lineTo(cx+s.width*.08,engT-s.height*.01)..close(), Paint()..color=Colors.white.withOpacity(0.85));
  }

  @override
  bool shouldRepaint(VehicleIconPainter old) =>
      old.type != type || old.bodyColor != bodyColor ||
      old.active != active || old.heading != heading;
}

// ═════════════════════════════════════════════════════════════════════════════
// DASHBOARD GEOCODER
// ═════════════════════════════════════════════════════════════════════════════
class _DashboardGeocoder {
  static final Set<String> _inFlight = {};
  static bool _running = false;

  static void geocodeAll(List<VehicleModel> vehicles, FleetProvider fleet) async {
    if (_running) return;
    _running = true;

    for (final v in vehicles) {
      final live = v.liveAddress;
      if (live != null && live.trim().isNotEmpty && live != 'Unknown location') continue;
      final lat = v.displayLat;
      final lng = v.displayLng;
      if (lat == null || lng == null || lat == 0.0 || lng == 0.0) continue;
      if (_inFlight.contains(v.id)) continue;
      _inFlight.add(v.id);
      await _geocodeSingle(v.id, lat, lng, fleet);
      await Future.delayed(const Duration(milliseconds: 600));
    }
    _running = false;
  }

  static Future<void> _geocodeSingle(
      String vehicleId, double lat, double lng, FleetProvider fleet) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?lat=$lat&lon=$lng&format=json&zoom=16&addressdetails=1',
      );
      final resp = await http.get(uri, headers: {
        'User-Agent':      'NVIQFleetTracker/1.0 (contact@yourdomain.com)',
        'Accept-Language': 'en',
      }).timeout(const Duration(seconds: 8));

      if (resp.statusCode != 200) { _inFlight.remove(vehicleId); return; }

      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      String address = '';

      if (body.containsKey('address')) {
        final a      = body['address'] as Map<String, dynamic>;
        final road   = a['road']          as String?;
        final suburb = a['suburb']        as String?
                    ?? a['neighbourhood'] as String?
                    ?? a['quarter']       as String?;
        final city   = a['city']          as String?
                    ?? a['town']          as String?
                    ?? a['village']       as String?
                    ?? a['county']        as String?;
        final state  = a['state']         as String?;
        final parts  = <String>[
          if (road   != null) road,
          if (suburb != null) suburb,
          if (city   != null) city,
          if (state  != null) state,
        ];
        if (parts.isNotEmpty) address = parts.join(', ');
      }

      if (address.isEmpty && body.containsKey('display_name')) {
        address = (body['display_name'] as String)
            .split(',').take(3).map((s) => s.trim()).join(', ');
      }

      if (address.isNotEmpty) {
        fleet.updateVehicleLiveAddress(vehicleId, address);
      }
    } catch (_) {
      // Silently fail
    } finally {
      _inFlight.remove(vehicleId);
    }
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// DASHBOARD SCREEN
// ═════════════════════════════════════════════════════════════════════════════
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  String? _filter;
  String  _searchQuery    = '';
  bool    _exporting      = false;
  bool    _geocodeStarted = false;
  final   _searchCtrl     = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // ✅ Refresh vehicles scoped to this user ONLY
      // FleetProvider.refreshVehicles() must query Firestore with:
      //   .where('ownerId', isEqualTo: currentUser.uid)
      final fleet = Provider.of<FleetProvider>(context, listen: false);
      fleet.refreshVehicles(force: true);
      _triggerGeocode();
    });
  }

  void _triggerGeocode() {
    if (_geocodeStarted) return;
    final fleet = Provider.of<FleetProvider>(context, listen: false);
    if (fleet.vehicles.isEmpty) {
      // No vehicles yet — nothing to geocode
      return;
    }
    _geocodeStarted = true;
    _DashboardGeocoder.geocodeAll(fleet.vehicles, fleet);
  }

  @override
  void dispose() { _searchCtrl.dispose(); super.dispose(); }

  // ══════════════════════════════════════════════════════════════════════════
  // PROFILE GATE
  // ══════════════════════════════════════════════════════════════════════════
  Future<bool> _checkProfileGate(AppColorScheme c) async {
    final ready = await isNviqProfileComplete();
    if (ready) return true;

    if (!mounted) return false;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(children: [
          const Icon(Icons.lock_outline_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Please complete your profile before adding a vehicle.',
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13),
            ),
          ),
        ]),
        backgroundColor: _kOrange.withOpacity(0.95),
        behavior:        SnackBarBehavior.floating,
        duration:        const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(12),
        action: SnackBarAction(
          label:     'Go to Profile',
          textColor: Colors.white,
          onPressed: () {
            if (mounted) {
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const ProfileScreen()));
            }
          },
        ),
      ),
    );

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );

    return false;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // EXPORT
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _export(FleetProvider fleet, AppColorScheme c) async {
    if (_exporting) return;
    if (fleet.vehicles.isEmpty) {
      _snack('No vehicles to export', _kOrange);
      return;
    }

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: c.card,
      barrierColor: c.isDark ? Colors.black54 : Colors.black26,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36, height: 4,
            margin: const EdgeInsets.only(bottom: 18),
            decoration: BoxDecoration(
                color: c.textMuted.withOpacity(0.25),
                borderRadius: BorderRadius.circular(2))),
          Row(children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.accent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: c.accent.withOpacity(0.30)),
              ),
              child: Icon(Icons.download_rounded, color: c.accent, size: 18),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Export Fleet Data',
                  style: GoogleFonts.rajdhani(
                      color: c.textPrimary, fontSize: 16,
                      fontWeight: FontWeight.w800)),
              Text('Choose export format',
                  style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 11)),
            ]),
          ]),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: () => Navigator.pop(context, 'csv'),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              decoration: BoxDecoration(
                color: _kGreen.withOpacity(0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _kGreen.withOpacity(0.25)),
              ),
              child: Row(children: [
                Container(
                  width: 42, height: 42,
                  decoration: BoxDecoration(
                      color: _kGreen.withOpacity(0.15), shape: BoxShape.circle),
                  child: const Icon(Icons.table_rows_rounded, color: _kGreen, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Export as CSV',
                      style: GoogleFonts.rajdhani(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w700, fontSize: 14)),
                  Text('Opens in Excel, Google Sheets, etc.',
                      style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 11)),
                ])),
                Icon(Icons.arrow_forward_ios_rounded, color: c.textMuted, size: 14),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => Navigator.pop(context, 'xlsx'),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              decoration: BoxDecoration(
                color: c.accent.withOpacity(0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.accent.withOpacity(0.25)),
              ),
              child: Row(children: [
                Container(
                  width: 42, height: 42,
                  decoration: BoxDecoration(
                      color: c.accent.withOpacity(0.15), shape: BoxShape.circle),
                  child: Icon(Icons.grid_on_rounded, color: c.accent, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Export as Excel (.xlsx)',
                      style: GoogleFonts.rajdhani(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w700, fontSize: 14)),
                  Text('Formatted spreadsheet with columns',
                      style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 11)),
                ])),
                Icon(Icons.arrow_forward_ios_rounded, color: c.textMuted, size: 14),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => Navigator.pop(context, null),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              alignment: Alignment.center,
              child: Text('Cancel',
                  style: GoogleFonts.rajdhani(
                      color: c.textSub, fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ),
        ]),
      ),
    );

    if (choice == null || !mounted) return;
    setState(() => _exporting = true);

    try {
      final svc = ExportService();
      if (choice == 'csv') {
        await svc.exportAndShareCSV(fleet.vehicles);
      } else {
        await svc.exportVehiclesToExcel(fleet.vehicles);
      }
      if (!mounted) return;
      _snack(
        choice == 'csv'
            ? 'CSV exported successfully ✅'
            : 'Excel exported successfully ✅',
        _kGreen,
      );
    } catch (e) {
      if (!mounted) return;
      _snack('Export failed: $e', _kRed);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _snack(String msg, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg,
          style: GoogleFonts.rajdhani(
              color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
      backgroundColor: color.withOpacity(0.9),
      behavior:        SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.all(12),
    ));
  }

  List<VehicleModel> _filtered(FleetProvider fleet) {
    var list = fleet.vehicles;
    switch (_filter) {
      case 'running':
        list = list.where((v) => v.status == VehicleStatus.moving).toList();
        break;
      case 'idle':
        list = list.where((v) => v.status == VehicleStatus.idle).toList();
        break;
      case 'stopped':
        list = list.where((v) =>
            v.status == VehicleStatus.offline ||
            v.status == VehicleStatus.parked).toList();
        break;
      case 'offline':
        list = list.where((v) => !v.isOnline).toList();
        break;
    }
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      list = list.where((v) =>
          (v.vehicleReg?.toLowerCase().contains(q) ?? false) ||
          v.name.toLowerCase().contains(q)).toList();
    }
    return list;
  }

  int _cnt(FleetProvider f, VehicleStatus s) =>
      f.vehicles.where((v) => v.status == s).length;
  int _cntStopped(FleetProvider f) =>
      f.vehicles.where((v) =>
          v.status == VehicleStatus.offline ||
          v.status == VehicleStatus.parked).length;

  // ══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        body: SafeArea(
          child: Consumer<FleetProvider>(
            builder: (_, fleet, __) {
              // Trigger geocode whenever vehicles appear
              if (!_geocodeStarted && fleet.vehicles.isNotEmpty) {
                _geocodeStarted = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _DashboardGeocoder.geocodeAll(fleet.vehicles, fleet);
                });
              }

              // ── BLANK STATE — No vehicles added yet ──────────────────────
              // This is the correct state for a brand-new user.
              // Vehicles only appear after the user adds them via the FAB.
              if (fleet.vehicles.isEmpty && !fleet.isLoading) {
                return _BlankState(
                  c: c,
                  onAddVehicle: () async {
                    final allowed = await _checkProfileGate(c);
                    if (!allowed || !mounted) return;
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const _AddVehicleScreen()),
                    );
                  },
                );
              }

              // ── LOADING STATE ────────────────────────────────────────────
              if (fleet.isLoading) {
                return Center(
                  child: CircularProgressIndicator(color: c.accent),
                );
              }

              // ── FULL DASHBOARD — User has vehicles ───────────────────────
              return RefreshIndicator(
                color: c.accent, backgroundColor: c.card,
                onRefresh: () async {
                  await fleet.refreshVehicles(force: true);
                  _DashboardGeocoder.geocodeAll(fleet.vehicles, fleet);
                },
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    _appBar(fleet, c),
                    SliverToBoxAdapter(child: _statBar(fleet, c)),
                    SliverToBoxAdapter(child: _searchBar(c)),

                    SliverToBoxAdapter(
                      child: FutureBuilder<bool>(
                        future: isNviqProfileComplete(),
                        builder: (_, snap) {
                          final complete = snap.data ?? true;
                          if (complete) return const SizedBox.shrink();
                          return _ProfileIncompleteBanner(c: c);
                        },
                      ),
                    ),

                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 100),
                      sliver:  _vehicleList(fleet, c),
                    ),
                  ],
                ),
              );
            },
          ),
        ),

        // ── FAB — only shown when user has vehicles; blank state has its own CTA
        floatingActionButton: Consumer<FleetProvider>(
          builder: (_, fleet, __) {
            if (fleet.vehicles.isEmpty) return const SizedBox.shrink();
            return FloatingActionButton.extended(
              onPressed: () async {
                final c = AppColors.of(context);
                final allowed = await _checkProfileGate(c);
                if (!allowed || !mounted) return;
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const _AddVehicleScreen()),
                );
              },
              backgroundColor: AppColors.of(context).accent,
              elevation: 6,
              icon:  const Icon(Icons.add_rounded, color: Colors.white),
              label: Text('Add Vehicle',
                  style: GoogleFonts.rajdhani(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      letterSpacing: 0.5)),
            );
          },
        ),
      ),
    );
  }

  // ── App bar ──────────────────────────────────────────────────────────────
  SliverAppBar _appBar(FleetProvider fleet, AppColorScheme c) => SliverAppBar(
    backgroundColor: c.card, floating: true, snap: true, elevation: 0,
    titleSpacing: 0,
    bottom: PreferredSize(
      preferredSize: const Size.fromHeight(1),
      child: Container(
        height: 1,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            Colors.transparent,
            c.accent.withOpacity(0.35),
            Colors.transparent,
          ]),
        ),
      ),
    ),
    leading: GestureDetector(
      onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => const ProfileScreen())),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [
              c.accent.withOpacity(0.25), _kPurple.withOpacity(0.15),
            ]),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.accent.withOpacity(0.35)),
          ),
          child: Icon(Icons.person_rounded, color: c.accent, size: 20),
        ),
      ),
    ),
    title: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [
        ShaderMask(
          shaderCallback: (r) => LinearGradient(
            colors: [c.accent, _kPurple],
          ).createShader(r),
          child: const Icon(Icons.satellite_alt_rounded,
              color: Colors.white, size: 16),
        ),
        const SizedBox(width: 8),
        Text('Fleet Dashboard',
            style: GoogleFonts.rajdhani(
                color: c.textPrimary, fontWeight: FontWeight.w700,
                fontSize: 17, letterSpacing: 0.8),
            maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    ),
    actions: [
      Consumer<FleetProvider>(
        builder: (_, fleet, __) {
          final live = fleet.vehicles.where((v) => v.isOnline).length;
          if (fleet.vehicles.isEmpty) return const SizedBox.shrink();
          return Center(
            child: Container(
              margin: const EdgeInsets.only(right: 4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color:  _kGreen.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _kGreen.withOpacity(0.30)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 5, height: 5,
                  decoration: BoxDecoration(
                    color: _kGreen, shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(color: _kGreen.withOpacity(0.6), blurRadius: 4),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Text('$live LIVE',
                    style: GoogleFonts.rajdhani(
                        color: _kGreen, fontSize: 10,
                        fontWeight: FontWeight.w800, letterSpacing: 0.5)),
              ]),
            ),
          );
        },
      ),

      IconButton(
        icon: _exporting
            ? SizedBox(
                width: 18, height: 18,
                child: CircularProgressIndicator(
                    color: c.textSub, strokeWidth: 2))
            : Icon(Icons.download_rounded, color: c.textSub, size: 21),
        onPressed: _exporting
            ? null
            : () => _export(
                Provider.of<FleetProvider>(context, listen: false), c),
      ),

      IconButton(
        icon: Icon(Icons.settings_rounded, color: c.textSub, size: 21),
        onPressed: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => const SettingsScreen())),
      ),
    ],
  );

  // ── Stat bar ──────────────────────────────────────────────────────────────
  Widget _statBar(FleetProvider fleet, AppColorScheme c) {
    final stats = [
      _StatItem('All',     fleet.vehicles.length,             _kPurple, Icons.directions_car_rounded, null),
      _StatItem('Running', _cnt(fleet, VehicleStatus.moving), _kGreen,  Icons.speed_rounded,          'running'),
      _StatItem('Idle',    _cnt(fleet, VehicleStatus.idle),   _kOrange, Icons.pause_circle_rounded,   'idle'),
      _StatItem('Stopped', _cntStopped(fleet),                _kRed,    Icons.stop_circle_rounded,    'stopped'),
    ];
    return Container(
      color: c.card,
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 14),
      child: Row(children: stats.map((s) {
        final active = _filter == s.filterKey;
        return Expanded(child: GestureDetector(
          onTap: () => setState(() => _filter = s.filterKey),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: active ? s.color.withOpacity(0.12) : c.cardMid,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: active
                      ? s.color.withOpacity(0.50)
                      : c.border,
                  width: active ? 1.5 : 1.0),
              boxShadow: active
                  ? [BoxShadow(color: s.color.withOpacity(0.18), blurRadius: 14)]
                  : [],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 40, height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: s.color.withOpacity(0.15),
                  border: Border.all(color: s.color.withOpacity(0.40), width: 1.5),
                ),
                child: Icon(s.icon, color: s.color, size: 18),
              ),
              const SizedBox(height: 5),
              Text('${s.count}',
                  style: GoogleFonts.orbitron(
                      fontWeight: FontWeight.w900, fontSize: 15,
                      color: c.textPrimary)),
              Text(s.label,
                  style: GoogleFonts.rajdhani(
                      fontSize: 9,
                      color: active ? s.color : c.textSub,
                      fontWeight: FontWeight.w700, letterSpacing: .5),
                  textAlign: TextAlign.center),
            ]),
          ),
        ));
      }).toList()),
    );
  }

  // ── Search bar ────────────────────────────────────────────────────────────
  Widget _searchBar(AppColorScheme c) => Container(
    color: c.card,
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    child: TextField(
      controller: _searchCtrl,
      style: GoogleFonts.rajdhani(fontSize: 14, color: c.textPrimary),
      onChanged: (v) => setState(() => _searchQuery = v),
      decoration: InputDecoration(
        hintText:  'Search by registration or name…',
        hintStyle: GoogleFonts.rajdhani(fontSize: 13, color: c.textSub),
        prefixIcon: Icon(Icons.search_rounded, color: c.accent, size: 18),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                icon: Icon(Icons.clear_rounded, color: c.textSub, size: 16),
                onPressed: () => setState(() {
                  _searchQuery = '';
                  _searchCtrl.clear();
                }))
            : null,
        filled: true, fillColor: c.cardMid,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide(color: c.accent.withOpacity(0.15))),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide(color: c.accent.withOpacity(0.15))),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide(color: c.accent, width: 1.5)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    ),
  );

  // ── Vehicle list ──────────────────────────────────────────────────────────
  Widget _vehicleList(FleetProvider fleet, AppColorScheme c) {
    final vehicles = _filtered(fleet);
    if (vehicles.isEmpty) {
      return SliverFillRemaining(
        child: Center(child: Column(
            mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.accent.withOpacity(0.08)),
            child: Icon(Icons.search_off_rounded,
                color: c.accent.withOpacity(0.35), size: 52),
          ),
          const SizedBox(height: 14),
          Text('No vehicles match filter',
              style: GoogleFonts.rajdhani(
                  color: c.textSub, fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text('Try a different search or filter',
              style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 12)),
        ])),
      );
    }
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (_, i) {
          final vehicle = vehicles[i];
          return _VehicleCard(
            key:     ValueKey(vehicle.id),
            vehicle: vehicle,
            onTrack: () => Navigator.push(context,
                MaterialPageRoute(
                  builder: (_) => LiveTrackingScreen(
                      selectedVehicleId: vehicle.id,
                      vehicles: const [], vehicleId: '',))),
            onHistory: () => Navigator.push(context,
                MaterialPageRoute(
                  builder: (_) => TripHistoryScreen(
                      vehicleId: vehicle.id,
                      initialFromDate: DateTime.now()
                          .subtract(const Duration(days: 90))))),
            onCreateTrip: () => Navigator.push(context,
                MaterialPageRoute(
                  builder: (_) => TripHistoryScreen(
                      vehicleId: vehicle.id,
                      reportMode: false,
                      openCreateTrip: true))),
          )
              .animate()
              .fadeIn(delay: (i * 45).ms, duration: 300.ms)
              .slideY(begin: 0.05, end: 0, duration: 280.ms);
        },
        childCount: vehicles.length,
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// BLANK STATE — shown to new users with zero vehicles
// ═════════════════════════════════════════════════════════════════════════════
class _BlankState extends StatelessWidget {
  final AppColorScheme c;
  final VoidCallback   onAddVehicle;

  const _BlankState({required this.c, required this.onAddVehicle});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        // ── App bar (minimal — no stats, no LIVE badge) ──────────────────
        SliverAppBar(
          backgroundColor: c.card,
          floating: true, snap: true, elevation: 0,
          titleSpacing: 0,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  Colors.transparent,
                  c.accent.withOpacity(0.35),
                  Colors.transparent,
                ]),
              ),
            ),
          ),
          leading: GestureDetector(
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const ProfileScreen())),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [
                    c.accent.withOpacity(0.25), _kPurple.withOpacity(0.15),
                  ]),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.accent.withOpacity(0.35)),
                ),
                child: Icon(Icons.person_rounded, color: c.accent, size: 20),
              ),
            ),
          ),
          title: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(children: [
              ShaderMask(
                shaderCallback: (r) => LinearGradient(
                  colors: [c.accent, _kPurple],
                ).createShader(r),
                child: const Icon(Icons.satellite_alt_rounded,
                    color: Colors.white, size: 16),
              ),
              const SizedBox(width: 8),
              Text('Fleet Dashboard',
                  style: GoogleFonts.rajdhani(
                      color: c.textPrimary, fontWeight: FontWeight.w700,
                      fontSize: 17, letterSpacing: 0.8)),
            ]),
          ),
          actions: [
            IconButton(
              icon: Icon(Icons.settings_rounded, color: c.textSub, size: 21),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen())),
            ),
          ],
        ),

        // ── Hero blank content ───────────────────────────────────────────
        SliverFillRemaining(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [

                // Animated icon container
                Container(
                  width: 120, height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [
                      c.accent.withOpacity(0.18),
                      c.accent.withOpacity(0.04),
                    ]),
                    border: Border.all(
                        color: c.accent.withOpacity(0.30), width: 1.5),
                  ),
                  child: Center(
                    child: ShaderMask(
                      shaderCallback: (r) => LinearGradient(
                        colors: [c.accent, _kPurple],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ).createShader(r),
                      child: const Icon(Icons.directions_car_rounded,
                          color: Colors.white, size: 54),
                    ),
                  ),
                )
                    .animate()
                    .fadeIn(duration: 600.ms)
                    .scale(begin: const Offset(0.8, 0.8), duration: 500.ms,
                        curve: Curves.easeOutBack),

                const SizedBox(height: 32),

                Text('Your Fleet is Empty',
                    style: GoogleFonts.rajdhani(
                        color: c.textPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5))
                    .animate().fadeIn(delay: 200.ms, duration: 400.ms)
                    .slideY(begin: 0.1, end: 0),

                const SizedBox(height: 10),

                Text(
                  'Add a vehicle to start tracking.\n'
                  'Each vehicle connects via its GPS device IMEI.',
                  style: GoogleFonts.rajdhani(
                      color: c.textSub,
                      fontSize: 13,
                      height: 1.6),
                  textAlign: TextAlign.center,
                )
                    .animate().fadeIn(delay: 300.ms, duration: 400.ms),

                const SizedBox(height: 36),

                // How it works — 3 steps
                _HowItWorksStep(
                  c: c,
                  icon: Icons.person_add_rounded,
                  color: _kPurple,
                  title: 'Complete your profile',
                  subtitle: 'Required before adding vehicles',
                  delay: 400,
                ),
                const SizedBox(height: 12),
                _HowItWorksStep(
                  c: c,
                  icon: Icons.gps_fixed_rounded,
                  color: _kGreen,
                  title: 'Install the PT06 GPS device',
                  subtitle: 'Note the 15-digit IMEI from the sticker',
                  delay: 480,
                ),
                const SizedBox(height: 12),
                _HowItWorksStep(
                  c: c,
                  icon: Icons.add_circle_rounded,
                  color: c.accent,
                  title: 'Tap Add Vehicle below',
                  subtitle: 'Enter IMEI to link device & start tracking',
                  delay: 560,
                ),

                const SizedBox(height: 36),

                // Primary CTA button
                GestureDetector(
                  onTap: onAddVehicle,
                  child: Container(
                    width: double.infinity,
                    height: 54,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: [c.accent, _kPurple]),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                            color: c.accent.withOpacity(0.35),
                            blurRadius: 16,
                            offset: const Offset(0, 4)),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.add_rounded,
                            color: Colors.white, size: 20),
                        const SizedBox(width: 10),
                        Text('Add My First Vehicle',
                            style: GoogleFonts.rajdhani(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                                letterSpacing: 0.5)),
                      ],
                    ),
                  ),
                )
                    .animate().fadeIn(delay: 650.ms, duration: 400.ms)
                    .slideY(begin: 0.1, end: 0),

                const SizedBox(height: 16),

                Text('You can add up to 16 vehicles per account',
                    style: GoogleFonts.rajdhani(
                        color: c.textMuted, fontSize: 11))
                    .animate().fadeIn(delay: 750.ms),

                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// HOW-IT-WORKS STEP TILE
// ─────────────────────────────────────────────────────────────────────────────
class _HowItWorksStep extends StatelessWidget {
  final AppColorScheme c;
  final IconData icon;
  final Color    color;
  final String   title;
  final String   subtitle;
  final int      delay;

  const _HowItWorksStep({
    required this.c,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.delay,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: c.cardMid,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.20)),
      ),
      child: Row(children: [
        Container(
          width: 40, height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withOpacity(0.15),
            border: Border.all(color: color.withOpacity(0.35)),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 14),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: GoogleFonts.rajdhani(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13)),
            const SizedBox(height: 2),
            Text(subtitle,
                style: GoogleFonts.rajdhani(
                    color: c.textSub, fontSize: 11)),
          ],
        )),
      ]),
    ).animate().fadeIn(delay: delay.ms, duration: 350.ms)
        .slideX(begin: -0.03, end: 0);
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// PROFILE INCOMPLETE BANNER
// ═════════════════════════════════════════════════════════════════════════════
class _ProfileIncompleteBanner extends StatelessWidget {
  final AppColorScheme c;
  const _ProfileIncompleteBanner({required this.c});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => const ProfileScreen())),
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            _kOrange.withOpacity(0.18), _kRed.withOpacity(0.10),
          ]),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _kOrange.withOpacity(0.45)),
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _kOrange.withOpacity(0.18), shape: BoxShape.circle),
            child: const Icon(Icons.person_add_rounded, color: _kOrange, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Profile setup required',
                  style: GoogleFonts.rajdhani(
                      color: _kOrange, fontSize: 13, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(
                'Complete your profile to register vehicles and see them on the dashboard.',
                style: GoogleFonts.rajdhani(
                    color: c.textSub, fontSize: 11, height: 1.4)),
            ]),
          ),
          const SizedBox(width: 8),
          Icon(Icons.arrow_forward_ios_rounded, color: _kOrange, size: 14),
        ]),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// VEHICLE CARD  (unchanged from v8)
// ═════════════════════════════════════════════════════════════════════════════
class _VehicleCard extends StatefulWidget {
  final VehicleModel vehicle;
  final VoidCallback onTrack;
  final VoidCallback onHistory;
  final VoidCallback onCreateTrip;

  const _VehicleCard({
    super.key,
    required this.vehicle,
    required this.onTrack,
    required this.onHistory,
    required this.onCreateTrip,
  });

  @override
  State<_VehicleCard> createState() => _VehicleCardState();
}

class _VehicleCardState extends State<_VehicleCard>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))
      ..repeat(reverse: true);
  }

  @override
  void dispose() { _pulseCtrl.dispose(); super.dispose(); }

  Color _statusColor(bool isOnline) {
    if (!isOnline) return const Color(0xff6a7890);
    return switch (widget.vehicle.status) {
      VehicleStatus.moving => _kGreen,
      VehicleStatus.idle   => _kOrange,
      VehicleStatus.parked => const Color(0xff4f8ef7),
      VehicleStatus.towing => Colors.deepOrange,
      _                    => const Color(0xff6a7890),
    };
  }

  String get _statusLabel {
    if (!widget.vehicle.isOnline) return 'OFFLINE';
    return switch (widget.vehicle.status) {
      VehicleStatus.moving => 'MOVING',
      VehicleStatus.idle   => 'IDLE',
      VehicleStatus.parked => 'PARKED',
      VehicleStatus.towing => 'TOWING',
      _                    => 'UNKNOWN',
    };
  }

  String get _regDisplay =>
      (widget.vehicle.vehicleReg?.isNotEmpty ?? false)
          ? widget.vehicle.vehicleReg!
          : widget.vehicle.name;

  String get _locationDisplay {
    final v = widget.vehicle;
    final live = v.liveAddress;
    if (live != null && live.trim().isNotEmpty && live != 'Unknown location')
      return live;
    final fls = v.formattedLocationStr;
    if (fls != null && fls.trim().isNotEmpty &&
        !_isCoordString(fls) && fls != 'Unknown location') return fls;
    final lklAddr = v.lastKnownLocation?.address;
    if (lklAddr != null && lklAddr.trim().isNotEmpty &&
        !_isCoordString(lklAddr) && lklAddr != 'Unknown location' &&
        lklAddr.length >= 10) return lklAddr;
    final loc = v.location;
    if (loc != null && loc.trim().isNotEmpty &&
        !_isCoordString(loc) && loc != 'Unknown location' &&
        loc.length >= 10) return loc;
    final lat = v.displayLat;
    final lng = v.displayLng;
    if (lat != null && lng != null && lat != 0.0 && lng != 0.0) {
      return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
    }
    return 'Location unavailable';
  }

  static bool _isCoordString(String s) =>
      RegExp(r'^-?\d+\.\d+\s*,\s*-?\d+\.\d+$').hasMatch(s.trim());

  bool get _isFetchingAddress => _isCoordString(_locationDisplay);

  Color _speedColor(double spd) {
    if (spd <= 0) return const Color(0xff6a7890);
    if (spd > 80) return _kRed;
    if (spd > 40) return _kOrange;
    return _kGreen;
  }

  double get _batt  => widget.vehicle.batteryVoltage ?? 0.0;
  bool   get _ignOn => widget.vehicle.ignitionOn ?? false;

  Color get _battColor {
    if (_batt <= 0)    return const Color(0xff6a7890);
    if (_batt >= 12.0) return _kGreen;
    if (_batt >= 10.0) return _kOrange;
    return _kRed;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final v         = widget.vehicle;
    final sc        = _statusColor(v.isOnline);
    final typeKey   = v.vehicleTypeKey;
    final typeColor = vehicleTypeColor(typeKey);
    final isMoving  = v.status == VehicleStatus.moving && v.isOnline;
    final speed     = v.speed;

    return GestureDetector(
      onTap:       widget.onTrack,
      onTapDown:   (_) => setState(() => _pressed = true),
      onTapUp:     (_) => setState(() => _pressed = false),
      onTapCancel: ()  => setState(() => _pressed = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: _pressed ? sc.withOpacity(0.5) : c.border,
            width: _pressed ? 1.5 : 1.0,
          ),
          boxShadow: _pressed
              ? [BoxShadow(
                  color: sc.withOpacity(0.18),
                  blurRadius: 20,
                  offset: const Offset(0, 6))]
              : [BoxShadow(
                  color: c.isDark
                      ? Colors.black.withOpacity(0.22)
                      : Colors.black.withOpacity(0.07),
                  blurRadius: 8,
                  offset: const Offset(0, 2))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (isMoving)
            Container(
              height: 2,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  Colors.transparent,
                  typeColor.withOpacity(0.9),
                  _kGreen.withOpacity(0.5),
                  Colors.transparent,
                ]),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(18)),
              ),
            ),

          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 76, height: 76,
                  child: Stack(children: [
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: RadialGradient(colors: [
                            typeColor.withOpacity(0.18),
                            typeColor.withOpacity(0.04),
                          ]),
                          border: Border.all(
                              color: typeColor.withOpacity(0.28), width: 1),
                        ),
                      ),
                    ),
                    Center(
                      child: VehicleImageWidget(
                        type: typeKey, color: typeColor,
                        size: 52, active: isMoving, showGlow: false,
                      ),
                    ),
                    Positioned(
                      top: 5, left: 5,
                      child: AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (_, __) => Container(
                          width: 9, height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: v.isOnline
                                ? sc.withOpacity(isMoving
                                    ? 0.6 + 0.4 * _pulseCtrl.value : 0.9)
                                : c.textMuted.withOpacity(0.5),
                            border: Border.all(color: c.card, width: 1.5),
                            boxShadow: v.isOnline && isMoving
                                ? [BoxShadow(
                                    color: sc.withOpacity(0.5 * _pulseCtrl.value),
                                    blurRadius: 6)]
                                : [],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 5, right: 5,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: _ignOn
                              ? _kGreen.withOpacity(0.15)
                              : c.cardMid,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                              color: _ignOn
                                  ? _kGreen.withOpacity(0.40)
                                  : c.border),
                        ),
                        child: Icon(Icons.bolt_rounded,
                            color: _ignOn
                                ? _kGreen
                                : c.textMuted.withOpacity(0.5),
                            size: 10),
                      ),
                    ),
                  ]),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(_regDisplay,
                              style: GoogleFonts.rajdhani(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: c.textPrimary),
                              overflow: TextOverflow.ellipsis),
                        ),
                        if (isMoving) ...[
                          const SizedBox(width: 6),
                          AnimatedBuilder(
                            animation: _pulseCtrl,
                            builder: (_, __) => Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 2),
                              decoration: BoxDecoration(
                                color: _kGreen.withOpacity(
                                    0.10 + 0.06 * _pulseCtrl.value),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                    color: _kGreen.withOpacity(
                                        0.35 + 0.20 * _pulseCtrl.value)),
                              ),
                              child: Text('LIVE',
                                  style: GoogleFonts.rajdhani(
                                      color: _kGreen, fontSize: 8,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.5)),
                            ),
                          ),
                        ],
                      ]),
                      const SizedBox(height: 5),
                      Row(children: [
                        AnimatedBuilder(
                          animation: _pulseCtrl,
                          builder: (_, __) => Container(
                            width: 6, height: 6,
                            decoration: BoxDecoration(
                              color: sc.withOpacity(
                                  isMoving
                                      ? 0.6 + 0.4 * _pulseCtrl.value
                                      : 1.0),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            '$_statusLabel  ·  ${v.lastUpdateAgo}',
                            style: GoogleFonts.rajdhani(
                                color: sc,
                                fontSize: 11,
                                fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ]),
                      const SizedBox(height: 5),
                      Row(children: [
                        Icon(Icons.speed_rounded,
                            color: _speedColor(speed), size: 11),
                        const SizedBox(width: 4),
                        Text('${speed.toStringAsFixed(0)} km/h',
                            style: GoogleFonts.rajdhani(
                                color: _speedColor(speed),
                                fontSize: 11,
                                fontWeight: FontWeight.w700)),
                        if (_batt > 0) ...[
                          const SizedBox(width: 12),
                          Icon(Icons.battery_charging_full_rounded,
                              color: _battColor.withOpacity(0.85), size: 11),
                          const SizedBox(width: 3),
                          Text('${_batt.toStringAsFixed(1)}V',
                              style: GoogleFonts.rajdhani(
                                  color: _battColor,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600)),
                        ],
                        if (_ignOn) ...[
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: _kGreen.withOpacity(0.10),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: _kGreen.withOpacity(0.30)),
                            ),
                            child: Text('IGN ON',
                                style: GoogleFonts.rajdhani(
                                    color: _kGreen,
                                    fontSize: 8,
                                    fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ]),
                      const SizedBox(height: 5),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _isFetchingAddress
                              ? _FetchingPinIcon(color: typeColor)
                              : Icon(Icons.location_on_rounded,
                                  color: typeColor.withOpacity(0.90),
                                  size: 12),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _locationDisplay,
                              style: GoogleFonts.rajdhani(
                                color: _isFetchingAddress
                                    ? c.textMuted.withOpacity(0.55)
                                    : c.textSub,
                                fontSize: 11,
                                fontStyle: _isFetchingAddress
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 6),

                GestureDetector(
                  onTap: () => _showTripOptions(context, AppColors.of(context)),
                  child: Container(
                    width: 32, height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.of(context).cardMid,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.of(context).border),
                    ),
                    child: Icon(Icons.more_vert_rounded,
                        color: AppColors.of(context).textSub, size: 16),
                  ),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  void _showTripOptions(BuildContext context, AppColorScheme c) {
    final v         = widget.vehicle;
    final typeKey   = v.vehicleTypeKey;
    final typeColor = vehicleTypeColor(typeKey);
    final sc        = _statusColor(v.isOnline);

    showModalBottomSheet(
      context: context,
      backgroundColor: c.card,
      barrierColor: c.isDark ? Colors.black54 : Colors.black26,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36, height: 4,
            margin: const EdgeInsets.only(bottom: 20),
            decoration: BoxDecoration(
                color: c.textMuted.withOpacity(0.25),
                borderRadius: BorderRadius.circular(2))),
          Row(children: [
            Container(
              width: 56, height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: RadialGradient(colors: [
                  typeColor.withOpacity(0.22), typeColor.withOpacity(0.05),
                ]),
                border: Border.all(color: typeColor.withOpacity(0.35)),
              ),
              child: Center(
                child: VehicleImageWidget(
                    type: typeKey, color: typeColor, size: 38, showGlow: false),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_regDisplay,
                  style: GoogleFonts.rajdhani(
                      color: c.textPrimary, fontSize: 17,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 3),
              Row(children: [
                Container(
                    width: 6, height: 6,
                    decoration: BoxDecoration(color: sc, shape: BoxShape.circle)),
                const SizedBox(width: 5),
                Text(_statusLabel,
                    style: GoogleFonts.rajdhani(
                        color: sc, fontSize: 11, fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Text('·  ${v.lastUpdateAgo}',
                    style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 11)),
              ]),
              const SizedBox(height: 4),
              Row(children: [
                Icon(Icons.location_on_rounded,
                    color: typeColor.withOpacity(0.90), size: 11),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(_locationDisplay,
                      style: GoogleFonts.rajdhani(
                          color: c.textSub, fontSize: 11,
                          fontWeight: FontWeight.w600),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ]),
            ])),
          ]),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: Container(height: 1, color: c.border)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('TRIP MANAGEMENT',
                  style: GoogleFonts.rajdhani(
                      color: c.textSub, fontSize: 9,
                      fontWeight: FontWeight.w800, letterSpacing: 1.5)),
            ),
            Expanded(child: Container(height: 1, color: c.border)),
          ]),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () { Navigator.pop(context); widget.onHistory(); },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 16),
              decoration: BoxDecoration(
                color: _kPurple.withOpacity(0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _kPurple.withOpacity(0.25)),
              ),
              child: Row(children: [
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(
                    color: _kPurple.withOpacity(0.15), shape: BoxShape.circle,
                    border: Border.all(color: _kPurple.withOpacity(0.30)),
                  ),
                  child: const Icon(Icons.history_rounded, color: _kPurple, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Trip History',
                      style: GoogleFonts.rajdhani(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w800, fontSize: 14)),
                  const SizedBox(height: 2),
                  Text('View last 3 months of trips',
                      style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 11)),
                ])),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _kPurple.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('90 DAYS',
                      style: GoogleFonts.rajdhani(
                          color: _kPurple, fontSize: 8,
                          fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                ),
                const SizedBox(width: 8),
                Icon(Icons.arrow_forward_ios_rounded, color: c.textSub, size: 13),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () { Navigator.pop(context); widget.onCreateTrip(); },
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 16),
              decoration: BoxDecoration(
                color: _kGreen.withOpacity(0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _kGreen.withOpacity(0.25)),
              ),
              child: Row(children: [
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(
                    color: _kGreen.withOpacity(0.15), shape: BoxShape.circle,
                    border: Border.all(color: _kGreen.withOpacity(0.30)),
                  ),
                  child: const Icon(Icons.add_location_alt_rounded,
                      color: _kGreen, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Create Trip',
                      style: GoogleFonts.rajdhani(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w800, fontSize: 14)),
                  const SizedBox(height: 2),
                  Text('Log a trip manually with map & time',
                      style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 11)),
                ])),
                Icon(Icons.arrow_forward_ios_rounded, color: c.textSub, size: 13),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.cardMid,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.border),
              ),
              child: Text('Cancel',
                  style: GoogleFonts.rajdhani(
                      color: c.textSub, fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ),
          ),
        ]),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// FETCHING PIN ICON
// ═════════════════════════════════════════════════════════════════════════════
class _FetchingPinIcon extends StatefulWidget {
  final Color color;
  const _FetchingPinIcon({required this.color});
  @override
  State<_FetchingPinIcon> createState() => _FetchingPinIconState();
}

class _FetchingPinIconState extends State<_FetchingPinIcon>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 1))
      ..repeat(reverse: true);
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _ctrl,
    builder: (_, __) => Icon(
      Icons.location_searching_rounded,
      color: widget.color.withOpacity(0.35 + 0.50 * _ctrl.value),
      size: 12,
    ),
  );
}

// ═════════════════════════════════════════════════════════════════════════════
// SHARED HELPERS
// ═════════════════════════════════════════════════════════════════════════════
class _StatItem {
  final String   label;
  final int      count;
  final Color    color;
  final IconData icon;
  final String?  filterKey;
  const _StatItem(this.label, this.count, this.color, this.icon, this.filterKey);
}

// ═════════════════════════════════════════════════════════════════════════════
// ADD VEHICLE SCREEN  (v8 styling preserved exactly)
// ═════════════════════════════════════════════════════════════════════════════
class _AddVehicleScreen extends StatefulWidget {
  const _AddVehicleScreen();
  @override
  State<_AddVehicleScreen> createState() => _AddVehicleScreenState();
}

class _AddVehicleScreenState extends State<_AddVehicleScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name    = TextEditingController();
  final _reg     = TextEditingController();
  final _imei    = TextEditingController();
  final _poc     = TextEditingController();
  final _phone   = TextEditingController();
  String _type   = 'car';
  bool   _saving = false;

  final _types = [
    'car', 'truck', 'bike', 'auto', 'bus', 'van', 'ambulance', 'tractor'
  ];

  @override
  void dispose() {
    _name.dispose(); _reg.dispose(); _imei.dispose();
    _poc.dispose();  _phone.dispose();
    super.dispose();
  }

  Future<void> _save(AppColorScheme c) async {
    if (!_formKey.currentState!.validate()) return;

    final ready = await isNviqProfileComplete();
    if (!ready && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text(
            'Please complete your profile before adding a vehicle.',
            style: TextStyle(color: Colors.white)),
        backgroundColor: _kOrange.withOpacity(0.9),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    setState(() => _saving = true);
    try {
      final fleet = Provider.of<FleetProvider>(context, listen: false);
      final pos   = await LocationService().getCurrentPosition();

      // ✅ Vehicle is registered under the current user's account.
      //    FleetProvider.registerVehicleWithImei() must set ownerId to
      //    FirebaseAuth.instance.currentUser!.uid before writing to Firestore.
      final vehicle = VehicleModel(
        id:         DateTime.now().millisecondsSinceEpoch.toString(),
        name:       _name.text.trim(),
        type:       VehicleType.values.firstWhere(
            (e) => e.name == _type, orElse: () => VehicleType.car),
        lat:        pos.lat, lng: pos.lng,
        speed:      0, fuel: 100, heading: 0,
        status:     VehicleStatus.idle,
        lastUpdate: DateTime.now(),
        vehicleReg: _reg.text.trim().toUpperCase(),
        pocName:    _poc.text.trim().isEmpty ? null : _poc.text.trim(),
        pocContact: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        isLive: false, gpsSignal: false, isOnline: false,
      );

      final ok = await fleet.registerVehicleWithImei(
          vehicle: vehicle, imei: _imei.text.trim());
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Row(children: [
          const Icon(Icons.check_circle_rounded, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text(
            ok
                ? '${vehicle.name} added! Appears on map when GPS connects.'
                : '${vehicle.name} saved locally.',
            style: GoogleFonts.rajdhani(
                color: Colors.white, fontSize: 13,
                fontWeight: FontWeight.w600))),
        ]),
        backgroundColor:
            ok ? _kGreen.withOpacity(0.9) : Colors.orange.withOpacity(0.9),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Failed: $e',
            style: GoogleFonts.rajdhani(color: Colors.white)),
        backgroundColor: _kRed.withOpacity(0.9),
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.card,
        elevation: 0,
        iconTheme: IconThemeData(color: c.textSub),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [
                Colors.transparent,
                c.accent.withOpacity(0.35),
                Colors.transparent,
              ]),
            ),
          ),
        ),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Add Vehicle',
              style: GoogleFonts.rajdhani(
                  color: c.textPrimary, fontSize: 17,
                  fontWeight: FontWeight.w800)),
          Text('Register your vehicle for tracking',
              style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 11)),
        ]),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  c.accent.withOpacity(0.12),
                  _kPurple.withOpacity(0.06),
                ]),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.accent.withOpacity(0.25)),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.gps_fixed_rounded, color: c.accent, size: 18),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('How IMEI connects your vehicle',
                      style: GoogleFonts.rajdhani(
                          color: c.textPrimary, fontSize: 13,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    'Enter the 15-digit IMEI from your PT06 device. '
                    'This links the tracker to this vehicle permanently.',
                    style: GoogleFonts.rajdhani(
                        color: c.textSub, fontSize: 11, height: 1.5)),
                ])),
              ]),
            ),
            const SizedBox(height: 20),

            _lbl('Vehicle Name *', c),
            _field(c: c, ctrl: _name, hint: 'e.g. My Swift Dzire',
                icon: Icons.directions_car_rounded,
                validator: (v) => v!.trim().isEmpty ? 'Required' : null),
            const SizedBox(height: 16),

            _lbl('Number Plate *', c),
            _field(c: c, ctrl: _reg, hint: 'UP80AB1234',
                icon: Icons.pin_rounded,
                caps: TextCapitalization.characters,
                validator: (v) => v!.trim().isEmpty ? 'Required' : null),
            const SizedBox(height: 16),

            _lbl('GPS Device IMEI * (15 digits)', c),
            StatefulBuilder(builder: (_, setSub) => TextFormField(
              controller:      _imei,
              keyboardType:    TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(15),
              ],
              style: GoogleFonts.rajdhani(
                  color: c.textPrimary, fontSize: 15, letterSpacing: 2),
              onChanged: (_) => setSub(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.gps_fixed_rounded,
                    color: _kGreen, size: 20),
                hintText: '356218606576971',
                hintStyle: TextStyle(
                    color: c.textMuted.withOpacity(0.5), letterSpacing: 2),
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Center(
                    widthFactor: 1,
                    child: Text('${_imei.text.length}/15',
                        style: TextStyle(
                            color: _imei.text.length == 15
                                ? _kGreen : c.textSub,
                            fontSize: 11)),
                  ),
                ),
                filled: true, fillColor: c.cardMid,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(color: _kGreen.withOpacity(0.3))),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(color: _kGreen.withOpacity(0.2))),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: const BorderSide(color: _kGreen, width: 2)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty)
                  return 'IMEI required for GPS tracking';
                if (v.trim().length != 15) return 'Must be exactly 15 digits';
                return null;
              },
            )),
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                '📍 Find on PT06 sticker or dial *#06# on device SIM',
                style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 10)),
            ),
            const SizedBox(height: 16),

            _lbl('Vehicle Type', c),
            SizedBox(
              height: 90,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: _types.map((t) {
                  final sel   = _type == t;
                  final color = vehicleTypeColor(t);
                  return GestureDetector(
                    onTap: () => setState(() => _type = t),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      margin: const EdgeInsets.only(right: 10),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        gradient: sel
                            ? LinearGradient(colors: [
                                color.withOpacity(0.30),
                                color.withOpacity(0.12),
                              ])
                            : null,
                        color: sel ? null : c.cardMid,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: sel ? color.withOpacity(0.65) : c.border,
                            width: sel ? 1.5 : 1.0),
                        boxShadow: sel
                            ? [BoxShadow(
                                color: color.withOpacity(0.20),
                                blurRadius: 10)]
                            : [],
                      ),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        VehicleImageWidget(
                            type: t,
                            color: sel ? color : c.textSub,
                            size: 44, showGlow: false),
                        const SizedBox(height: 4),
                        Text(
                          t[0].toUpperCase() + t.substring(1),
                          style: GoogleFonts.rajdhani(
                              color: sel ? color : c.textSub,
                              fontSize: 9, fontWeight: FontWeight.w700),
                        ),
                      ]),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),

            _lbl('Driver / POC Name', c),
            _field(c: c, ctrl: _poc, hint: 'Ramesh Kumar',
                icon: Icons.person_rounded),
            const SizedBox(height: 16),

            _lbl('Driver / POC Phone', c),
            _field(c: c, ctrl: _phone, hint: '+91 9876543210',
                icon: Icons.phone_rounded,
                type: TextInputType.phone),
            const SizedBox(height: 32),

            GestureDetector(
              onTap: _saving ? null : () => _save(c),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: double.infinity, height: 54,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: _saving
                          ? [c.accent.withOpacity(0.4), _kPurple.withOpacity(0.4)]
                          : [c.accent, _kPurple]),
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: _saving
                      ? []
                      : [BoxShadow(
                          color: c.accent.withOpacity(0.35),
                          blurRadius: 16,
                          offset: const Offset(0, 4))],
                ),
                child: Center(
                  child: _saving
                      ? const SizedBox(
                          width: 20, height: 20,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2.5))
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.gps_fixed_rounded,
                              color: Colors.white, size: 18),
                          const SizedBox(width: 8),
                          Text('Register & Enable Tracking',
                              style: GoogleFonts.rajdhani(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14, letterSpacing: 0.5)),
                        ]),
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _lbl(String t, AppColorScheme c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t,
            style: GoogleFonts.rajdhani(
                color: c.textSub, fontSize: 12,
                fontWeight: FontWeight.w600)));

  Widget _field({
    required AppColorScheme c,
    required TextEditingController ctrl,
    required String hint,
    required IconData icon,
    TextInputType?     type,
    TextCapitalization caps = TextCapitalization.words,
    String? Function(String?)? validator,
  }) =>
      TextFormField(
        controller: ctrl, keyboardType: type,
        textCapitalization: caps,
        style: GoogleFonts.rajdhani(color: c.textPrimary, fontSize: 14),
        decoration: InputDecoration(
          prefixIcon: Icon(icon, color: c.accent, size: 18),
          hintText:   hint,
          hintStyle:  GoogleFonts.rajdhani(
              color: c.textMuted.withOpacity(0.60), fontSize: 13),
          filled: true, fillColor: c.cardMid,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: c.accent.withOpacity(0.15))),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: c.accent.withOpacity(0.15))),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide(color: c.accent, width: 1.5)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
        validator: validator,
      );
}