// Clean Settings bottom sheet for Mahjong Bloom.
import 'package:flutter/material.dart';

import 'bloom_theme.dart';
import 'bloom_widgets.dart';

class SettingsSheet extends StatelessWidget {
  const SettingsSheet({
    super.key,
    required this.musicOn,
    required this.soundOn,
    required this.bestScore,
    required this.bestLevel,
    required this.onToggleMusic,
    required this.onToggleSound,
    required this.onResetProgress,
  });

  final bool musicOn;
  final bool soundOn;
  final int bestScore;
  final int bestLevel;
  final VoidCallback onToggleMusic;
  final VoidCallback onToggleSound;
  final VoidCallback onResetProgress;

  static Future<void> show(
    BuildContext context, {
    required bool musicOn,
    required bool soundOn,
    required int bestScore,
    required int bestLevel,
    required VoidCallback onToggleMusic,
    required VoidCallback onToggleSound,
    required VoidCallback onResetProgress,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: BloomColors.surfaceJade,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => SettingsSheet(
        musicOn: musicOn,
        soundOn: soundOn,
        bestScore: bestScore,
        bestLevel: bestLevel,
        onToggleMusic: onToggleMusic,
        onToggleSound: onToggleSound,
        onResetProgress: onResetProgress,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(BloomRadii.pill),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Settings',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                TogglePill(
                  onIcon: Icons.music_note_rounded,
                  offIcon: Icons.music_off_rounded,
                  label: 'Music',
                  on: musicOn,
                  onTap: () {
                    onToggleMusic();
                    Navigator.pop(context);
                  },
                ),
                TogglePill(
                  onIcon: Icons.volume_up_rounded,
                  offIcon: Icons.volume_off_rounded,
                  label: 'Sound',
                  on: soundOn,
                  onTap: () {
                    onToggleSound();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.08),
                borderRadius: BorderRadius.circular(BloomRadii.md),
                border: Border.all(color: Colors.white.withOpacity(0.14)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Saved Progress',
                    style: TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Best $bestScore · Lv $bestLevel',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  onResetProgress();
                },
                icon: const Icon(Icons.restart_alt_rounded,
                    color: BloomColors.roseGold),
                label: const Text(
                  'Reset Saved High Score',
                  style: TextStyle(
                    color: BloomColors.roseGold,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Center(
              child: Text(
                'Mahjong Bloom v1.0.0',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
