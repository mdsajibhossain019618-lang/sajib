// Reusable UI components for Mahjong Bloom.
import 'dart:math';

import 'package:flutter/material.dart';

import 'bloom_theme.dart';

class GardenBackground extends StatelessWidget {
  const GardenBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: BloomColors.backgroundGradient,
        ),
        child: CustomPaint(
          painter: _GardenPainter(),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _GardenPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(7);
    final petal = Paint()..color = BloomColors.pink.withOpacity(0.11);
    final leaf = Paint()..color = const Color(0xFF2ECC8C).withOpacity(0.10);
    final glow = Paint()..color = BloomColors.gold.withOpacity(0.08);
    for (var i = 0; i < 42; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final r = 5 + rng.nextDouble() * 16;
      canvas.drawCircle(
        Offset(x, y),
        r,
        i % 3 == 0
            ? glow
            : i.isEven
                ? petal
                : leaf,
      );
    }
    canvas.drawCircle(
      Offset(size.width / 2, -size.height * 0.14),
      size.width * 0.72,
      Paint()..color = const Color(0xFFFFD6AA).withOpacity(0.10),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class BloomLogo extends StatelessWidget {
  const BloomLogo({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: [
          BoxShadow(
            color: BloomColors.pink.withOpacity(0.42),
            blurRadius: 32,
            spreadRadius: 1,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: Colors.black.withOpacity(0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.24),
        child: Image.asset(
          'assets/logo.png',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            decoration: const BoxDecoration(
              gradient: BloomColors.jadeButtonGradient,
            ),
            child: Center(
              child: Icon(
                Icons.local_florist_rounded,
                size: size * 0.52,
                color: BloomColors.ivory,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class BloomTitle extends StatelessWidget {
  const BloomTitle({super.key, required this.fontSize});
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (r) => const LinearGradient(
        colors: [
          Color(0xFFFFF3D6),
          BloomColors.gold,
          BloomColors.roseGold,
          BloomColors.pink,
        ],
      ).createShader(r),
      child: Text(
        'Mahjong Bloom',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          color: Colors.white,
          letterSpacing: 0.4,
          height: 1.08,
          shadows: const [Shadow(color: Colors.black45, blurRadius: 8)],
        ),
      ),
    );
  }
}

class GlossyButton extends StatelessWidget {
  const GlossyButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.fontSize = 20,
    this.colors,
    this.expand = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final double fontSize;
  final List<Color>? colors;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = colors ?? const [BloomColors.pink, BloomColors.roseGold];
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BloomRadii.pill),
        child: Ink(
          width: expand ? double.infinity : null,
          padding: EdgeInsets.symmetric(
            horizontal: expand ? 20 : fontSize * 1.15,
            vertical: fontSize * 0.54,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: c,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(BloomRadii.pill),
            border: Border.all(color: Colors.white.withOpacity(0.45), width: 1.4),
            boxShadow: [
              BoxShadow(
                color: c.last.withOpacity(0.42),
                blurRadius: 16,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: fontSize * 1.15),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatChip extends StatelessWidget {
  const StatChip({
    super.key,
    required this.icon,
    required this.text,
    this.accent = BloomColors.gold,
    this.compact = false,
  });

  final IconData icon;
  final String text;
  final Color accent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 13,
        vertical: compact ? 5 : 7,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.12),
        borderRadius: BorderRadius.circular(BloomRadii.pill),
        border: Border.all(color: Colors.white.withOpacity(0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: accent, size: compact ? 15 : 18),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              color: Colors.white,
              fontSize: compact ? 12.5 : 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class TogglePill extends StatelessWidget {
  const TogglePill({
    super.key,
    required this.onIcon,
    required this.offIcon,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final IconData onIcon;
  final IconData offIcon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BloomRadii.pill),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: on
                  ? const [BloomColors.jade, BloomColors.jadeLight]
                  : const [Color(0xFF455A64), Color(0xFF31414A)],
            ),
            borderRadius: BorderRadius.circular(BloomRadii.pill),
            border: Border.all(color: Colors.white.withOpacity(0.32)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.24),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(on ? onIcon : offIcon, color: Colors.white, size: 18),
              const SizedBox(width: 6),
              Text(
                '$label ${on ? 'ON' : 'OFF'}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    required this.onBack,
    this.trailing,
  });

  final String title;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          style: IconButton.styleFrom(
            backgroundColor: Colors.white.withOpacity(0.14),
            minimumSize: const Size(44, 44),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class ConfettiPainter extends CustomPainter {
  ConfettiPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = Random(42);
    const colors = [
      BloomColors.pink,
      BloomColors.gold,
      Color(0xFF2ECC8C),
      BloomColors.roseGold,
      Colors.white,
    ];
    for (var i = 0; i < 100; i++) {
      final x0 = rng.nextDouble() * size.width;
      final speed = 0.55 + rng.nextDouble() * 0.7;
      final y = ((rng.nextDouble() + t * speed) % 1.15) * size.height;
      final sway = sin((t * 6) + i) * 16;
      final paint = Paint()..color = colors[i % colors.length].withOpacity(0.9);
      canvas.save();
      canvas.translate(x0 + sway, y);
      canvas.rotate(t * 7 + i);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-5, -3, 10, 6),
          const Radius.circular(2),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ConfettiPainter old) => old.t != t;
}
