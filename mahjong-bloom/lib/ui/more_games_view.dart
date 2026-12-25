// Responsive, searchable More Games catalog view.
import 'package:flutter/material.dart';

import '../more_games.dart';
import 'bloom_theme.dart';
import 'bloom_widgets.dart';

class MoreGamesView extends StatefulWidget {
  const MoreGamesView({
    super.key,
    required this.onBack,
    required this.onTapGame,
  });

  final VoidCallback onBack;
  final void Function(MoreGame game) onTapGame;

  @override
  State<MoreGamesView> createState() => _MoreGamesViewState();
}

class _MoreGamesViewState extends State<MoreGamesView> {
  List<MoreGame> _games = kMoreGames.where((g) => g.order >= 1).toList();
  String _query = '';

  @override
  void initState() {
    super.initState();
    () async {
      final cached = await MoreGamesService.instance.cached();
      if (mounted) {
        setState(() => _games = cached.where((g) => g.order >= 1).toList());
      }
      final fresh = await MoreGamesService.instance.refresh();
      if (mounted) {
        setState(() => _games = fresh.where((g) => g.order >= 1).toList());
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final visible = q.isEmpty
        ? _games
        : _games.where((g) => g.name.toLowerCase().contains(q)).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: PageHeader(
            title: 'More Games',
            onBack: widget.onBack,
            trailing: StatChip(
              icon: Icons.apps_rounded,
              text: '${visible.length}',
              compact: true,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Search games...',
              hintStyle: const TextStyle(color: Colors.white54),
              prefixIcon: const Icon(Icons.search_rounded, color: Colors.white54),
              filled: true,
              fillColor: Colors.white.withOpacity(0.11),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(BloomRadii.pill),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.2)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(BloomRadii.pill),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.2)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(BloomRadii.pill),
                borderSide: const BorderSide(color: BloomColors.gold),
              ),
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 720
                  ? 5
                  : constraints.maxWidth >= 520
                      ? 4
                      : 3;
              if (visible.isEmpty) {
                return const Center(
                  child: Text(
                    'No matching games found.',
                    style: TextStyle(color: Colors.white70),
                  ),
                );
              }
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 22),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 14,
                  childAspectRatio: 0.78,
                ),
                itemCount: visible.length,
                itemBuilder: (context, i) {
                  final game = visible[i];
                  final isThis = game.packageId == 'com.sajib.mahjong_bloom';
                  return _GameTileCard(
                    game: game,
                    isThis: isThis,
                    onTap: () => widget.onTapGame(game),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _GameTileCard extends StatelessWidget {
  const _GameTileCard({
    required this.game,
    required this.isThis,
    required this.onTap,
  });

  final MoreGame game;
  final bool isThis;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: game.colors,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: isThis
                      ? BloomColors.gold
                      : Colors.white.withOpacity(0.45),
                  width: isThis ? 2.5 : 1.3,
                ),
                boxShadow: [
                  BoxShadow(
                    color: game.colors.last.withOpacity(0.45),
                    blurRadius: 12,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 8,
                    top: 6,
                    child: Container(
                      width: 30,
                      height: 16,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(BloomRadii.pill),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Image.asset(
                        'assets/more_games/${game.packageId.replaceFirst('com.sajib.', '').replaceAll('_', '-')}.png',
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Center(
                          child: Icon(moreGameSymbol(game),
                              color: Colors.white, size: 42),
                        ),
                      ),
                    ),
                  ),
                  if (isThis)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: BloomColors.gold,
                          borderRadius: BorderRadius.circular(BloomRadii.pill),
                        ),
                        child: const Text(
                          'PLAYING',
                          style: TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF4E342E),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            game.name,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              height: 1.12,
            ),
          ),
        ],
      ),
    );
  }
}
