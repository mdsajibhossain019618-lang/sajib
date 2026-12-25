// Modern, categorized, responsive Home screen for Mahjong Bloom.
import 'dart:math';

import 'package:flutter/material.dart';

import '../mahjong.dart';
import 'bloom_theme.dart';
import 'bloom_widgets.dart';

class HomeView extends StatelessWidget {
  const HomeView({
    super.key,
    required this.bestScore,
    required this.bestLevel,
    required this.selectedLevel,
    required this.musicOn,
    required this.soundOn,
    required this.onLevelChanged,
    required this.onPlay,
    required this.onOpenHowTo,
    required this.onOpenMoreGames,
    required this.onOpenSettings,
    required this.onToggleMusic,
    required this.onToggleSound,
  });

  final int bestScore;
  final int bestLevel;
  final int selectedLevel;
  final bool musicOn;
  final bool soundOn;
  final ValueChanged<int> onLevelChanged;
  final VoidCallback onPlay;
  final VoidCallback onOpenHowTo;
  final VoidCallback onOpenMoreGames;
  final VoidCallback onOpenSettings;
  final VoidCallback onToggleMusic;
  final VoidCallback onToggleSound;

  @override
  Widget build(BuildContext context) {
    final spec = specForLevel(selectedLevel);
    final tier = tierLabelForLevel(selectedLevel);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 680;
        final logoSize = compact ? 116.0 : min(156.0, constraints.maxWidth * 0.38);
        final titleSize = compact ? 32.0 : 38.0;

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, compact ? 10 : 18, 20, 18),
              child: Column(
                children: [
                  // Top quick utility row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      StatChip(
                        icon: Icons.emoji_events_rounded,
                        text: 'Best $bestScore',
                        compact: true,
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          StatChip(
                            icon: Icons.flag_rounded,
                            text: 'Max Lv $bestLevel',
                            accent: BloomColors.jadeLight,
                            compact: true,
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: onOpenSettings,
                            tooltip: 'Settings',
                            icon: const Icon(Icons.settings_rounded,
                                color: Colors.white),
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.white.withOpacity(0.14),
                              minimumSize: const Size(40, 40),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 14 : 22),

                  // Hero Logo & Title
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 580),
                    curve: Curves.easeOutBack,
                    builder: (_, v, child) => Transform.scale(
                      scale: 0.84 + 0.16 * v.clamp(0, 1),
                      child: child,
                    ),
                    child: BloomLogo(size: logoSize),
                  ),
                  const SizedBox(height: 14),
                  BloomTitle(fontSize: titleSize),
                  const SizedBox(height: 6),
                  const Text(
                    'Pair free garden tiles, build combos & relax',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 13.5),
                  ),
                  SizedBox(height: compact ? 16 : 22),

                  // Organized Level Picker Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    decoration: BoxDecoration(
                      gradient: BloomColors.glassCardGradient,
                      borderRadius: BorderRadius.circular(BloomRadii.lg),
                      border: Border.all(color: Colors.white.withOpacity(0.22)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          tier,
                          style: const TextStyle(
                            color: BloomColors.gold,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _StepButton(
                              icon: Icons.remove_rounded,
                              enabled: selectedLevel > 1,
                              onTap: () {
                                if (selectedLevel > 1) {
                                  onLevelChanged(selectedLevel - 1);
                                }
                              },
                            ),
                            Column(
                              children: [
                                Text(
                                  'LEVEL $selectedLevel',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${spec.pairs} pairs · ${spec.seconds}s · ${spec.faceKinds} kinds',
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                            _StepButton(
                              icon: Icons.add_rounded,
                              enabled: true,
                              onTap: () => onLevelChanged(selectedLevel + 1),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: compact ? 16 : 20),

                  // Primary CTA
                  GlossyButton(
                    label: 'PLAY LEVEL $selectedLevel',
                    icon: Icons.play_arrow_rounded,
                    fontSize: 22,
                    expand: true,
                    onTap: onPlay,
                  ),
                  const SizedBox(height: 14),

                  // Categorized Secondary Actions (2x1 Grid)
                  Row(
                    children: [
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.menu_book_rounded,
                          label: 'How to Play',
                          subtitle: 'Rules & tips',
                          accent: BloomColors.jadeLight,
                          onTap: onOpenHowTo,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.grid_view_rounded,
                          label: 'More Games',
                          subtitle: '50+ titles',
                          accent: BloomColors.amber,
                          onTap: onOpenMoreGames,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Independent Audio Controls
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      TogglePill(
                        onIcon: Icons.music_note_rounded,
                        offIcon: Icons.music_off_rounded,
                        label: 'Music',
                        on: musicOn,
                        onTap: onToggleMusic,
                      ),
                      TogglePill(
                        onIcon: Icons.volume_up_rounded,
                        offIcon: Icons.volume_off_rounded,
                        label: 'Sound',
                        on: soundOn,
                        onTap: onToggleSound,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        customBorder: const CircleBorder(),
        child: Ink(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            gradient: enabled
                ? const LinearGradient(
                    colors: [BloomColors.roseGold, BloomColors.pink],
                  )
                : null,
            color: enabled ? null : Colors.white.withOpacity(0.10),
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            color: enabled ? Colors.white : Colors.white38,
            size: 26,
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BloomRadii.md),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            gradient: BloomColors.glassCardGradient,
            borderRadius: BorderRadius.circular(BloomRadii.md),
            border: Border.all(color: Colors.white.withOpacity(0.2)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
