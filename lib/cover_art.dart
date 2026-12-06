// Artwork: a deterministic vinyl disc, drawn in code. No bundled images and no
// album art — the user approved this look for every audio.
//
// The disc has a dark vinyl body, concentric grooves, a slowly moving gloss and
// a blue centre label with the spindle hole. It spins only while its track is
// actually playing, one turn every 8 s.
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Neon accent used for glow, selection and primary CTAs.
const Color kNeonBlue = Color(0xFF2C8BFF);

/// Kept for the notification payload: the native side ignores it now that the
/// notification draws the same disc, but the channel still carries an int.
const int coverCount = 68;

/// Shadow tints, one per image index, used for the neon bloom.
const List<Color> _accents = [
  Color(0xFF2C8BFF), Color(0xFF22D3EE), Color(0xFF818CF8), Color(0xFFA855F7),
  Color(0xFFEC4899), Color(0xFF10B981), Color(0xFFF59E0B), Color(0xFF3B82F6),
  Color(0xFF38BDF8), Color(0xFF6366F1), Color(0xFFF472B6), Color(0xFF2DD4BF),
];

int coverIndexFor(String seed) {
  if (seed.isEmpty) return 0;
  var h = 0;
  for (final unit in seed.codeUnits) {
    h = (h * 31 + unit) & 0x7fffffff;
  }
  return h % coverCount;
}

Color coverAccent(String seed) =>
    _accents[coverIndexFor(seed) % _accents.length];

/// Vinyl disc artwork.
///
/// [size] is a logical pixel edge; leave it null and the widget fills the
/// space its parent gives it (used by the full-page player). [spinning] turns
/// the disc; pass true only while the represented audio is playing.
class CoverArt extends StatefulWidget {
  final String seed;
  final double? size;
  final bool glow;
  final bool spinning;
  /// Kept for call-site compatibility. The disc is always circular.
  final BorderRadius? radius;

  const CoverArt({
    super.key,
    required this.seed,
    this.size,
    this.glow = false,
    this.spinning = false,
    this.radius,
  });

  @override
  State<CoverArt> createState() => _CoverArtState();
}

class _CoverArtState extends State<CoverArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  /// Different starting angles keep two neighbouring discs from looking like
  /// the exact same frame of the same animation.
  double get _startTurns => (coverIndexFor(widget.seed) % 360) / 360.0;

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant CoverArt old) {
    super.didUpdateWidget(old);
    if (widget.spinning == old.spinning) return;
    if (widget.spinning) {
      _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = coverAccent(widget.seed);
    return LayoutBuilder(
      builder: (context, constraints) {
        final edge = widget.size ?? _edgeFor(context, constraints);
        return SizedBox(
          width: edge,
          height: edge,
          child: RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: widget.glow
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.45),
                          blurRadius: edge * 0.22,
                          spreadRadius: edge * 0.01,
                          offset: Offset(0, edge * 0.05),
                        ),
                      ]
                    : null,
              ),
              child: AnimatedBuilder(
                animation: _spin,
                builder: (context, child) => Transform.rotate(
                  angle: (_startTurns + _spin.value) * 2 * math.pi,
                  child: child,
                ),
                child: ClipOval(
                  child: CustomPaint(
                    painter: _DiscPainter(edge: edge, accent: accent),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  double _edgeFor(BuildContext context, BoxConstraints constraints) {
    if (constraints.hasBoundedWidth && constraints.hasBoundedHeight) {
      return math.min(constraints.maxWidth, constraints.maxHeight);
    }
    if (constraints.hasBoundedWidth) return constraints.maxWidth;
    if (constraints.hasBoundedHeight) return constraints.maxHeight;
    return MediaQuery.sizeOf(context).width;
  }
}

class _DiscPainter extends CustomPainter {
  final double edge;
  final Color accent;

  _DiscPainter({required this.edge, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    if (r <= 0) return;
    final rect = Rect.fromCircle(center: c, radius: r);

    // Vinyl body: near-black with a subtle centre lift and a faint rim.
    final body = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0xFF1A1F28),
          Color(0xFF0E1118),
          Color(0xFF05070B),
          Color(0xFF0A0D13),
          Color(0xFF171B22),
        ],
        stops: [0.0, 0.34, 0.62, 0.82, 1.0],
      ).createShader(rect);
    canvas.drawCircle(c, r, body);

    // Concentric grooves. Skipped on very small discs where they would just
    // turn into noise.
    if (edge >= 56) {
      final groove = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, edge * 0.0014);
      final step = math.max(2.4, edge * 0.009);
      for (double rr = r * 0.955; rr > r * 0.235; rr -= step) {
        groove.color = Colors.white.withValues(alpha: 0.032);
        canvas.drawCircle(c, rr, groove);
      }
      // A brighter groove boundary just inside the rim.
      canvas.drawCircle(
        c,
        r * 0.965,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.8, edge * 0.002)
          ..color = Colors.white.withValues(alpha: 0.06),
      );
    }

    // Gloss: a soft rotating sweep. Screen blending keeps it reading as light
    // on the black vinyl instead of a grey overlay.
    final sheen = Paint()
      ..blendMode = BlendMode.screen
      ..shader = const SweepGradient(
        colors: [
          Color(0x22FFFFFF),
          Color(0x0AFFFFFF),
          Color(0x00FFFFFF),
          Color(0x00FFFFFF),
          Color(0x18FFFFFF),
          Color(0x28FFFFFF),
        ],
        stops: [0.0, 0.10, 0.26, 0.70, 0.86, 1.0],
        transform: GradientRotation(-math.pi / 2),
      ).createShader(rect);
    canvas.drawCircle(c, r, sheen);

    // Centre label: the one fixed piece of colour, the approved blue.
    final labelR = r * 0.355;
    final labelRect = Rect.fromCircle(center: c, radius: labelR);
    final label = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.26, -0.30),
        radius: 0.95,
        colors: [
          Color(0xFF7DBBFF),
          kNeonBlue,
          Color(0xFF1660C4),
          Color(0xFF0C3E86),
        ],
        stops: [0.0, 0.34, 0.72, 1.0],
      ).createShader(labelRect);
    canvas.drawCircle(c, labelR, label);

    // Two hairline rings on the label.
    canvas.drawCircle(
      c,
      labelR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, edge * 0.0035)
        ..color = Colors.white.withValues(alpha: 0.13),
    );
    canvas.drawCircle(
      c,
      labelR * 0.82,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, edge * 0.002)
        ..color = Colors.white.withValues(alpha: 0.16),
    );

    // Spindle hole.
    final spindleR = labelR * 0.13;
    final spindleRect = Rect.fromCircle(center: c, radius: spindleR);
    final spindle = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.35, -0.40),
        radius: 0.9,
        colors: [Color(0xFF1B2330), Color(0xFF05070B)],
      ).createShader(spindleRect);
    canvas.drawCircle(c, spindleR, spindle);
    canvas.drawCircle(
      c,
      spindleR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.9, edge * 0.0028)
        ..color = Colors.white.withValues(alpha: 0.12),
    );

    // Faint outer rim highlight so the disc edge is visible on dark surfaces.
    canvas.drawCircle(
      c,
      r * 0.985,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, edge * 0.0025)
        ..color = Colors.white.withValues(alpha: accent.a * 0.10),
    );
  }

  @override
  bool shouldRepaint(covariant _DiscPainter old) =>
      old.edge != edge || old.accent != accent;
}

/// Simple two-stop gradient tile for playlists. Playlists never borrow the
/// disc the audios use; each one gets its own calm gradient from its id, so a
/// playlist is always recognisable at a glance.
class PlaylistArt extends StatelessWidget {
  final String seed;
  final double? size;
  final bool glow;
  final BorderRadius? radius;

  const PlaylistArt({
    super.key,
    required this.seed,
    this.size,
    this.glow = false,
    this.radius,
  });

  static const List<List<Color>> _pairs = [
    [Color(0xFF1D4ED8), Color(0xFF0B1A33)],
    [Color(0xFF0E7490), Color(0xFF081C26)],
    [Color(0xFF4F46E5), Color(0xFF12102B)],
    [Color(0xFF0F766E), Color(0xFF06201C)],
    [Color(0xFF7C3AED), Color(0xFF180F2E)],
    [Color(0xFFB91C1C), Color(0xFF210B0F)],
    [Color(0xFF9A3412), Color(0xFF1E0F08)],
    [Color(0xFFBE185D), Color(0xFF240A18)],
    [Color(0xFF155E75), Color(0xFF071A22)],
    [Color(0xFF334155), Color(0xFF0B111B)],
  ];

  int get _index => coverIndexFor(seed) % _pairs.length;

  @override
  Widget build(BuildContext context) {
    final colors = _pairs[_index];
    final accent = colors.first;
    final art = LayoutBuilder(
      builder: (context, constraints) {
        final edge = size ??
            (constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width);
        final r = radius ?? BorderRadius.circular(edge * 0.2);
        return Container(
          decoration: BoxDecoration(
            borderRadius: r,
            boxShadow: glow
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.45),
                      blurRadius: 26,
                      spreadRadius: 1,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: r,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: _index.isEven
                      ? Alignment.topLeft
                      : Alignment.topRight,
                  end: Alignment.bottomCenter,
                  colors: colors,
                ),
              ),
              child: DecoratedBox(
                // Soft light from the top so the flat fill still has depth.
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(-0.6, -0.8),
                    radius: 1.4,
                    colors: [
                      Colors.white.withValues(alpha: 0.18),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    if (size == null) return art;
    return SizedBox(width: size, height: size, child: art);
  }
}
