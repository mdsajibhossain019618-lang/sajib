// Illustrated How to Play screen with visual Free vs Blocked tile demo.
import 'package:flutter/material.dart';

import 'bloom_theme.dart';
import 'bloom_widgets.dart';

class HowToView extends StatelessWidget {
  const HowToView({
    super.key,
    required this.onBack,
    required this.onPlayNow,
  });

  final VoidCallback onBack;
  final VoidCallback onPlayNow;

  @override
  Widget build(BuildContext context) {
    final rules = <(String, String, String)>[
      (
        '🌸',
        'Match two identical FREE tiles',
        'A tile is free when nothing sits on top and its left or right side is open.',
      ),
      (
        '🌑',
        'Blocked tiles stay dimmed',
        'Covered or squeezed tiles shake when tapped — clear neighbors first.',
      ),
      (
        '❤️',
        'Wrong pair costs a heart',
        'You start every level with 3 hearts. Pick carefully when matching.',
      ),
      (
        '🔥',
        'Chain fast matches for combos',
        'Match another pair within 4 seconds to multiply your score.',
      ),
      (
        '⏰',
        'Clear before time runs out',
        'Levels scale up with more layers, new blooms, and tighter clocks.',
      ),
      (
        '🎁',
        'Power-ups when you need help',
        'Hint, Shuffle, Undo and +30s are always ready via rewarded video ads.',
      ),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          children: [
            PageHeader(title: 'How to Play', onBack: onBack),
            const SizedBox(height: 16),

            // Visual Mini Example: Free vs Blocked
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: BloomColors.glassCardGradient,
                borderRadius: BorderRadius.circular(BloomRadii.lg),
                border: Border.all(color: Colors.white.withOpacity(0.24)),
              ),
              child: const Column(
                children: [
                  Text(
                    'Quick Visual Rule',
                    style: TextStyle(
                      color: BloomColors.gold,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _MiniTile(emoji: '🌸', blocked: false),
                      SizedBox(width: 4),
                      _MiniTile(emoji: '🎋', blocked: true),
                      SizedBox(width: 4),
                      _MiniTile(emoji: '🌸', blocked: false),
                    ],
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Side tiles are FREE to tap — middle tile is blocked.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            for (var i = 0; i < rules.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  gradient: BloomColors.glassCardGradient,
                  borderRadius: BorderRadius.circular(BloomRadii.md),
                  border: Border.all(color: Colors.white.withOpacity(0.2)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 50,
                      height: 60,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Colors.white, BloomColors.ivory],
                        ),
                        borderRadius: BorderRadius.circular(BloomRadii.sm),
                        border: Border.all(color: BloomColors.roseGold, width: 2),
                      ),
                      child: Text(
                        rules[i].$1,
                        style: const TextStyle(fontSize: 26),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rules[i].$2,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            rules[i].$3,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            GlossyButton(
              label: 'PLAY NOW',
              icon: Icons.play_arrow_rounded,
              expand: true,
              onTap: onPlayNow,
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniTile extends StatelessWidget {
  const _MiniTile({required this.emoji, required this.blocked});
  final String emoji;
  final bool blocked;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          width: 48,
          height: 58,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Colors.white, BloomColors.ivory],
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: blocked ? BloomColors.roseGold : BloomColors.gold,
              width: blocked ? 1.5 : 2.5,
            ),
          ),
          child: Text(emoji, style: const TextStyle(fontSize: 24)),
        ),
        if (blocked)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: BloomColors.blockedMask.withOpacity(0.5),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
      ],
    );
  }
}
