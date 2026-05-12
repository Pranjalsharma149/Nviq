// lib/screens/splash_screen.dart
//
// NviQ Fleet — Premium Animated Splash Screen
// No image assets required. Pure canvas + typography.
//
// Design direction: "Dark Intelligence" — deep space blacks with electric
// blue accents. A central animated hexagonal emblem built from pure canvas
// painting serves as the visual anchor. Staggered text reveals, scanning
// line effects, and a live particle field create a premium tech aesthetic.

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

// ── Palette ────────────────────────────────────────────────────────────────
const _bg0        = Color(0xff030508);
const _bg1        = Color(0xff060c18);
const _bg2        = Color(0xff08101f);
const _blue       = Color(0xff3d7fff);
const _blueLight  = Color(0xff6fa3ff);
const _blueDim    = Color(0xff1a3d80);
const _cyan       = Color(0xff00d4ff);
const _white      = Colors.white;

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {

  // Master sequencer (3 s total visible duration)
  late AnimationController _seq;

  // Infinite ambients
  late AnimationController _hexRotate;   // slow outer hex ring rotation
  late AnimationController _pulse;       // breathing glow
  late AnimationController _scan;        // horizontal scan line
  late AnimationController _particles;  // particle field drift
  late AnimationController _loader;     // bottom progress bar

  // Derived from _seq
  late Animation<double> _hexScale;
  late Animation<double> _hexFade;
  late Animation<double> _hexInnerScale;
  late Animation<double> _brandFade;
  late Animation<Offset>  _brandSlide;
  late Animation<double> _tagFade;
  late Animation<Offset>  _tagSlide;
  late Animation<double> _subFade;
  late Animation<Offset>  _subSlide;
  late Animation<double> _loaderFade;

  // Particle data (generated once)
  final List<_Particle> _pts = [];
  final _rng = math.Random(42);

  @override
  void initState() {
    super.initState();

    // Generate particles
    for (int i = 0; i < 55; i++) {
      _pts.add(_Particle(
        x:      _rng.nextDouble(),
        y:      _rng.nextDouble(),
        radius: 0.8 + _rng.nextDouble() * 1.6,
        speed:  0.00008 + _rng.nextDouble() * 0.00018,
        angle:  _rng.nextDouble() * 2 * math.pi,
        opacity: 0.08 + _rng.nextDouble() * 0.22,
      ));
    }

    // ── Sequencer ──────────────────────────────────────────────────────────
    _seq = AnimationController(
      vsync:    this,
      duration: const Duration(milliseconds: 2600),
    );

    // Hex emblem: 0–600 ms
    _hexFade = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _seq,
            curve: const Interval(0.00, 0.23, curve: Curves.easeOut)));
    _hexScale = Tween<double>(begin: 0.3, end: 1.0).animate(
        CurvedAnimation(parent: _seq,
            curve: const Interval(0.00, 0.28, curve: Curves.easeOutBack)));
    _hexInnerScale = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _seq,
            curve: const Interval(0.10, 0.35, curve: Curves.easeOutBack)));

    // Brand NviQ: 500–1100 ms
    _brandFade = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _seq,
            curve: const Interval(0.19, 0.50, curve: Curves.easeOut)));
    _brandSlide = Tween<Offset>(
            begin: const Offset(0, 0.4), end: Offset.zero)
        .animate(CurvedAnimation(parent: _seq,
            curve: const Interval(0.19, 0.50, curve: Curves.easeOutCubic)));

    // "Drive with Data": 850–1500 ms
    _tagFade = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _seq,
            curve: const Interval(0.38, 0.68, curve: Curves.easeOut)));
    _tagSlide = Tween<Offset>(
            begin: const Offset(0, 0.35), end: Offset.zero)
        .animate(CurvedAnimation(parent: _seq,
            curve: const Interval(0.38, 0.68, curve: Curves.easeOutCubic)));

    // "Intelligence Platform": 1200–1900 ms
    _subFade = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _seq,
            curve: const Interval(0.55, 0.85, curve: Curves.easeOut)));
    _subSlide = Tween<Offset>(
            begin: const Offset(0, 0.3), end: Offset.zero)
        .animate(CurvedAnimation(parent: _seq,
            curve: const Interval(0.55, 0.85, curve: Curves.easeOutCubic)));

    // Loader bar: 1700–2600 ms
    _loaderFade = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _seq,
            curve: const Interval(0.72, 1.00, curve: Curves.easeOut)));

    // ── Ambients ───────────────────────────────────────────────────────────
    _hexRotate = AnimationController(
      vsync:    this,
      duration: const Duration(seconds: 18),
    )..repeat();

    _pulse = AnimationController(
      vsync:    this,
      duration: const Duration(milliseconds: 2600),
    )..repeat(reverse: true);

    _scan = AnimationController(
      vsync:    this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    _particles = AnimationController(
      vsync:    this,
      duration: const Duration(seconds: 60),
    )..repeat();

    _loader = AnimationController(
      vsync:    this,
      duration: const Duration(milliseconds: 2000),
    );

    // Start sequence
    _seq.forward();
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted) _loader.forward();
    });

    // Navigate
    Future.delayed(const Duration(milliseconds: 4000), () {
      if (mounted) Navigator.of(context).pushReplacementNamed('/login');
    });
  }

  @override
  void dispose() {
    _seq.dispose();
    _hexRotate.dispose();
    _pulse.dispose();
    _scan.dispose();
    _particles.dispose();
    _loader.dispose();
    super.dispose();
  }

  // ──────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Scaffold(
      backgroundColor: _bg0,
      body: Stack(
        fit: StackFit.expand,
        children: [

          // Layer 1 — gradient background
          _buildBg(),

          // Layer 2 — particle field
          AnimatedBuilder(
            animation: _particles,
            builder: (_, __) => CustomPaint(
              size: size,
              painter: _ParticlePainter(_pts, _particles.value),
            ),
          ),

          // Layer 3 — scan line
          AnimatedBuilder(
            animation: _scan,
            builder: (_, __) => _ScanLine(progress: _scan.value, size: size),
          ),

          // Layer 4 — ambient centre glow
          AnimatedBuilder(
            animation: _pulse,
            builder: (_, __) => Align(
              alignment: const Alignment(0, -0.18),
              child: _glowDisc(_pulse.value),
            ),
          ),

          // Layer 5 — hex emblem
          Align(
            alignment: const Alignment(0, -0.26),
            child: ScaleTransition(
              scale: _hexScale,
              child: FadeTransition(
                opacity: _hexFade,
                child: SizedBox(
                  width: 170,
                  height: 170,
                  child: AnimatedBuilder(
                    animation: Listenable.merge(
                        [_hexRotate, _pulse, _hexInnerScale]),
                    builder: (_, __) => CustomPaint(
                      painter: _HexEmblemPainter(
                        rotAngle:   _hexRotate.value * 2 * math.pi,
                        pulse:      _pulse.value,
                        innerScale: _hexInnerScale.value,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Layer 6 — text content
          _buildTextContent(),

          // Layer 7 — bottom loader
          _buildLoader(size),

          // Layer 8 — top + bottom vignettes
          _buildVignettes(),
        ],
      ),
    );
  }

  // ── Background ─────────────────────────────────────────────────────────────
  Widget _buildBg() => Container(
    decoration: const BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(0.0, -0.4),
        radius: 1.3,
        colors: [_bg2, _bg1, _bg0],
        stops:  [0.0,  0.5,  1.0],
      ),
    ),
  );

  // ── Ambient glow disc ──────────────────────────────────────────────────────
  Widget _glowDisc(double pulse) => Container(
    width:  300 + 30 * pulse,
    height: 300 + 30 * pulse,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [
          _blue.withOpacity(0.13 + 0.07 * pulse),
          _blue.withOpacity(0.05 + 0.04 * pulse),
          Colors.transparent,
        ],
        stops: const [0.0, 0.5, 1.0],
      ),
    ),
  );

  // ── Text content ───────────────────────────────────────────────────────────
  Widget _buildTextContent() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 32),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Push below the emblem
        const SizedBox(height: 210),

        // ── NviQ ──────────────────────────────────────────────────────────
        SlideTransition(
          position: _brandSlide,
          child: FadeTransition(
            opacity: _brandFade,
            child: _buildBrandName(),
          ),
        ),

        const SizedBox(height: 6),

        // ── Thin accent line ──────────────────────────────────────────────
        FadeTransition(
          opacity: _tagFade,
          child: _accentLine(),
        ),

        const SizedBox(height: 18),

        // ── Drive with Data ───────────────────────────────────────────────
        SlideTransition(
          position: _tagSlide,
          child: FadeTransition(
            opacity: _tagFade,
            child: Text(
              'Drive with Data',
              style: GoogleFonts.orbitron(
                color:       _blueLight,
                fontSize:    17,
                fontWeight:  FontWeight.w600,
                letterSpacing: 3.5,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),

        const SizedBox(height: 12),

        // ── Intelligence Platform ─────────────────────────────────────────
        SlideTransition(
          position: _subSlide,
          child: FadeTransition(
            opacity: _subFade,
            child: Text(
              'Intelligence Platform',
              style: GoogleFonts.rajdhani(
                color:       _white.withOpacity(0.36),
                fontSize:    13,
                fontWeight:  FontWeight.w400,
                letterSpacing: 5.0,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    ),
  );

  // ── Brand name: NviQ ──────────────────────────────────────────────────────
  Widget _buildBrandName() => RichText(
    textAlign: TextAlign.center,
    text: TextSpan(
      children: [
        TextSpan(
          text: 'N',
          style: GoogleFonts.orbitron(
            color:       _white,
            fontSize:    62,
            fontWeight:  FontWeight.w900,
            height:      1.0,
            shadows: [
              Shadow(
                color:      _blue.withOpacity(0.6),
                blurRadius: 20,
              ),
            ],
          ),
        ),
        TextSpan(
          text: 'vi',
          style: GoogleFonts.orbitron(
            color:       _white.withOpacity(0.55),
            fontSize:    62,
            fontWeight:  FontWeight.w200,
            height:      1.0,
            letterSpacing: 2,
          ),
        ),
        TextSpan(
          text: 'Q',
          style: GoogleFonts.orbitron(
            color:       _cyan,
            fontSize:    62,
            fontWeight:  FontWeight.w900,
            height:      1.0,
            shadows: [
              Shadow(
                color:      _cyan.withOpacity(0.7),
                blurRadius: 24,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  // ── Accent line ────────────────────────────────────────────────────────────
  Widget _accentLine() => Container(
    height: 1.0,
    margin: const EdgeInsets.symmetric(horizontal: 48),
    decoration: BoxDecoration(
      gradient: LinearGradient(colors: [
        Colors.transparent,
        _blue.withOpacity(0.7),
        _cyan.withOpacity(0.5),
        Colors.transparent,
      ]),
    ),
  );

  // ── Bottom progress loader ─────────────────────────────────────────────────
  Widget _buildLoader(Size size) => Positioned(
    bottom: 52,
    left:   0,
    right:  0,
    child: FadeTransition(
      opacity: _loaderFade,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Animated bar
          AnimatedBuilder(
            animation: _loader,
            builder: (_, __) {
              final w = size.width * 0.52 * _loader.value;
              return Center(
                child: Container(
                  width:  size.width * 0.52,
                  height: 2,
                  decoration: BoxDecoration(
                    color:        _white.withOpacity(0.06),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width:  w,
                    height: 2,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      gradient: const LinearGradient(
                        colors: [_blue, _cyan],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color:      _cyan.withOpacity(0.55),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          Text(
            'INITIALIZING',
            style: GoogleFonts.rajdhani(
              color:       _white.withOpacity(0.22),
              fontSize:    10,
              fontWeight:  FontWeight.w600,
              letterSpacing: 5,
            ),
          ),
        ],
      ),
    ),
  );

  // ── Vignettes ──────────────────────────────────────────────────────────────
  Widget _buildVignettes() => Stack(
    children: [
      Positioned(
        top: 0, left: 0, right: 0, height: 160,
        child: IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end:   Alignment.bottomCenter,
                colors: [_bg0, _bg0.withOpacity(0)],
              ),
            ),
          ),
        ),
      ),
      Positioned(
        bottom: 0, left: 0, right: 0, height: 140,
        child: IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end:   Alignment.topCenter,
                colors: [_bg0, _bg0.withOpacity(0)],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

// ══════════════════════════════════════════════════════════════════════════════
// HEX EMBLEM PAINTER
// Draws a layered hexagonal emblem:
//   • Outer dashed rotation ring
//   • 3 concentric hexagons (outer rotates)
//   • Inner animated circuit lines
//   • Centre pulsing core dot
// ══════════════════════════════════════════════════════════════════════════════
class _HexEmblemPainter extends CustomPainter {
  final double rotAngle;
  final double pulse;
  final double innerScale;

  _HexEmblemPainter({
    required this.rotAngle,
    required this.pulse,
    required this.innerScale,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width  / 2;
    final cy = size.height / 2;
    final c  = Offset(cx, cy);

    canvas.save();
    canvas.translate(cx, cy);

    // ── Outer dashed circle ──────────────────────────────────────────────
    _drawDashedCircle(canvas, 78, 24,
        _blue.withOpacity(0.20 + 0.08 * pulse), 1.0, rotAngle);

    // ── Outer hexagon (rotates slowly) ────────────────────────────────────
    canvas.rotate(rotAngle * 0.4);
    _drawHex(canvas, 68,
        Paint()
          ..color       = _blue.withOpacity(0.30 + 0.12 * pulse)
          ..style       = PaintingStyle.stroke
          ..strokeWidth = 1.2);
    canvas.rotate(-rotAngle * 0.4);

    // ── Middle hexagon (counter-rotates) ─────────────────────────────────
    canvas.rotate(-rotAngle * 0.25);
    _drawHex(canvas, 52,
        Paint()
          ..color       = _blueLight.withOpacity(0.22 + 0.10 * pulse)
          ..style       = PaintingStyle.stroke
          ..strokeWidth = 1.0);
    canvas.rotate(rotAngle * 0.25);

    // ── Inner scaled group ────────────────────────────────────────────────
    canvas.scale(innerScale);

    // Inner hex fill (very dim)
    _drawHex(canvas, 36,
        Paint()
          ..color = _blue.withOpacity(0.07 + 0.05 * pulse)
          ..style = PaintingStyle.fill);

    // Inner hex border
    _drawHex(canvas, 36,
        Paint()
          ..color       = _cyan.withOpacity(0.50 + 0.20 * pulse)
          ..style       = PaintingStyle.stroke
          ..strokeWidth = 1.5);

    // ── 6 radial tick marks ───────────────────────────────────────────────
    final tickPaint = Paint()
      ..color       = _blueLight.withOpacity(0.40)
      ..strokeWidth = 1.0
      ..strokeCap   = StrokeCap.round;
    for (int i = 0; i < 6; i++) {
      final a = i * math.pi / 3 - math.pi / 6;
      canvas.drawLine(
        Offset(math.cos(a) * 40, math.sin(a) * 40),
        Offset(math.cos(a) * 50, math.sin(a) * 50),
        tickPaint,
      );
    }

    // ── Centre core ───────────────────────────────────────────────────────
    // Glow
    canvas.drawCircle(Offset.zero, 14 + 4 * pulse,
        Paint()
          ..color      = _blue.withOpacity(0.18 + 0.12 * pulse)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    // Bright dot
    canvas.drawCircle(Offset.zero, 7,
        Paint()
          ..shader = const RadialGradient(
            colors: [_cyan, _blue],
          ).createShader(Rect.fromCircle(
              center: Offset.zero, radius: 7)));
    // Core specular
    canvas.drawCircle(const Offset(-2, -2), 2.5,
        Paint()..color = _white.withOpacity(0.55));

    canvas.restore();
  }

  void _drawHex(Canvas canvas, double r, Paint paint) {
    final path = Path();
    for (int i = 0; i < 6; i++) {
      final a = i * math.pi / 3 - math.pi / 6;
      final x = r * math.cos(a);
      final y = r * math.sin(a);
      if (i == 0) path.moveTo(x, y);
      else        path.lineTo(x, y);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  void _drawDashedCircle(Canvas canvas, double radius, int dashes,
      Color color, double strokeW, double offset) {
    final paint = Paint()
      ..color       = color
      ..style       = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap   = StrokeCap.round;

    final step    = 2 * math.pi / dashes;
    final dashLen = step * 0.45;

    for (int i = 0; i < dashes; i++) {
      final start = i * step + offset;
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: radius),
        start,
        dashLen,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_HexEmblemPainter old) =>
      old.rotAngle != rotAngle ||
      old.pulse    != pulse    ||
      old.innerScale != innerScale;
}

// ══════════════════════════════════════════════════════════════════════════════
// PARTICLE PAINTER
// ══════════════════════════════════════════════════════════════════════════════
class _Particle {
  double x, y;
  final double radius;
  final double speed;
  final double angle;
  final double opacity;

  _Particle({
    required this.x,
    required this.y,
    required this.radius,
    required this.speed,
    required this.angle,
    required this.opacity,
  });
}

class _ParticlePainter extends CustomPainter {
  final List<_Particle> particles;
  final double          t; // 0..1 looping

  _ParticlePainter(this.particles, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final p in particles) {
      final px = (p.x + math.cos(p.angle) * p.speed * t * 10000) % 1.0;
      final py = (p.y + math.sin(p.angle) * p.speed * t * 10000) % 1.0;
      paint.color = _blueLight.withOpacity(p.opacity);
      canvas.drawCircle(
        Offset(px * size.width, py * size.height),
        p.radius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ParticlePainter old) => old.t != t;
}

// ══════════════════════════════════════════════════════════════════════════════
// SCAN LINE
// A thin horizontal shimmer that sweeps top→bottom repeatedly
// ══════════════════════════════════════════════════════════════════════════════
class _ScanLine extends StatelessWidget {
  final double progress;
  final Size   size;

  const _ScanLine({required this.progress, required this.size});

  @override
  Widget build(BuildContext context) {
    // Ease in-out so it accelerates from top and decelerates at bottom
    final eased = Curves.easeInOut.transform(progress);
    final y     = eased * size.height;

    return IgnorePointer(
      child: CustomPaint(
        size: size,
        painter: _ScanPainter(y: y, width: size.width),
      ),
    );
  }
}

class _ScanPainter extends CustomPainter {
  final double y;
  final double width;
  _ScanPainter({required this.y, required this.width});

  @override
  void paint(Canvas canvas, Size size) {
    // Thin bright line
    canvas.drawRect(
      Rect.fromLTWH(0, y - 0.5, width, 1.0),
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            _blue.withOpacity(0.18),
            _cyan.withOpacity(0.22),
            _blue.withOpacity(0.18),
            Colors.transparent,
          ],
          stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
        ).createShader(Rect.fromLTWH(0, y, width, 1)),
    );
    // Soft glow band above the line
    canvas.drawRect(
      Rect.fromLTWH(0, y - 24, width, 24),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end:   Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            _blue.withOpacity(0.04),
          ],
        ).createShader(Rect.fromLTWH(0, y - 24, width, 24)),
    );
  }

  @override
  bool shouldRepaint(_ScanPainter old) => old.y != y;
}