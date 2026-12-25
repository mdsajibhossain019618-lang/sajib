// Mahjong Bloom unified UI design tokens (ivory / jade / rose-gold garden theme).
import 'package:flutter/material.dart';

class BloomColors {
  BloomColors._();

  static const Color jade = Color(0xFF0E7A5F);
  static const Color jadeLight = Color(0xFF14A680);
  static const Color deepJade = Color(0xFF07332E);
  static const Color abyssJade = Color(0xFF05221E);
  static const Color surfaceJade = Color(0xFF0B4A3E);
  static const Color tileEdgeTop = Color(0xFF16A07C);
  static const Color tileEdgeBottom = Color(0xFF08523F);

  static const Color ivory = Color(0xFFFFF8E7);
  static const Color cream = Color(0xFFFFFDF8);
  static const Color roseGold = Color(0xFFE8917C);
  static const Color pink = Color(0xFFF472A0);
  static const Color pinkDeep = Color(0xFFD64579);
  static const Color gold = Color(0xFFFFC440);
  static const Color amber = Color(0xFFFF9F1C);
  static const Color danger = Color(0xFFFF5C6C);

  static const Color blockedMask = Color(0xFF072923);

  static const List<Color> faceAccents = <Color>[
    Color(0xFFE91E63),
    Color(0xFFFF5252),
    Color(0xFFFFB300),
    Color(0xFFF06292),
    Color(0xFF43A047),
    Color(0xFF2E7D32),
    Color(0xFF29B6F6),
    Color(0xFFFFC107),
    Color(0xFFFF8A65),
    Color(0xFF8E24AA),
    Color(0xFFE53935),
    Color(0xFFD32F2F),
    Color(0xFF5C6BC0),
    Color(0xFFFFCA28),
    Color(0xFF00ACC1),
    Color(0xFFFFB300),
    Color(0xFFFF7043),
    Color(0xFF26A69A),
    Color(0xFFFDD835),
    Color(0xFFFB8C00),
    Color(0xFF7CB342),
    Color(0xFF3949AB),
    Color(0xFF26A69A),
    Color(0xFFEC407A),
  ];

  static const LinearGradient backgroundGradient = LinearGradient(
    colors: [Color(0xFF0C5244), deepJade, abyssJade],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient primaryCtaGradient = LinearGradient(
    colors: [pink, roseGold],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient jadeButtonGradient = LinearGradient(
    colors: [jadeLight, jade],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient goldButtonGradient = LinearGradient(
    colors: [Color(0xFFFFB300), Color(0xFFFF7A59)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient glassCardGradient = LinearGradient(
    colors: [Color(0x28FFFFFF), Color(0x10FFFFFF)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

class BloomRadii {
  BloomRadii._();

  static const double sm = 12;
  static const double md = 18;
  static const double lg = 24;
  static const double xl = 32;
  static const double pill = 999;
}

/// Returns a garden tier label for the selected level stepper.
String tierLabelForLevel(int level) {
  if (level <= 3) return 'Garden Meadow';
  if (level <= 6) return 'Rose Courtyard';
  if (level <= 9) return 'Jade Terrace';
  if (level <= 12) return 'Lotus Pond';
  return 'Royal Conservatory';
}
