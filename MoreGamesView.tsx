import React, { useMemo, useState } from 'react';
import { ArrowLeft, Search } from 'lucide-react';
import { DESIGN_TOKENS } from '../design/tokens';
import { MORE_GAMES } from '../data/moreGames';
import { Copy } from '../game/i18n';
import { soundEngine } from '../game/audio';

interface MoreGamesViewProps {
  copy: Copy;
  onBack: () => void;
  onSelectToast: (msg: string) => void;
}

/**
 * Searchable glossy squircle catalogue preserving all 51 More Games entries.
 */
export const MoreGamesView: React.FC<MoreGamesViewProps> = ({ copy, onBack, onSelectToast }) => {
  const [query, setQuery] = useState('');

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return MORE_GAMES;
    return MORE_GAMES.filter((g) => g.name.toLowerCase().includes(q));
  }, [query]);

  return (
    <div className="fixed inset-0 flex flex-col animate-screen-in">
      <div className="safe-top px-4 pb-3 bg-[#140D33]/85 backdrop-blur-md border-b border-white/10 shrink-0">
        <div className="flex items-center justify-between gap-3 mb-3">
          <button
            onClick={() => {
              soundEngine.click();
              onBack();
            }}
            className="btn-3d h-11 px-3.5 rounded-2xl bg-[#2B1E66] border border-white/15 flex items-center gap-2 font-display font-semibold text-sm text-white"
            style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
          >
            <ArrowLeft className="w-4 h-4" />
            <span>{copy.back}</span>
          </button>

          <h2 className="font-display text-lg sm:text-xl font-bold text-white">
            {copy.moreGames} ({filtered.length})
          </h2>

          <div className="w-16" aria-hidden="true" />
        </div>

        <div className="relative max-w-md mx-auto">
          <Search className="w-4 h-4 text-white/55 absolute left-3.5 top-1/2 -translate-y-1/2 pointer-events-none" />
          <input
            type="text"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder={copy.searchGames}
            className="w-full h-11 pl-10 pr-4 rounded-2xl bg-[#231954] border border-white/15 text-sm text-white placeholder:text-white/45 focus:outline-none focus:ring-2 focus:ring-[#32AAFF]"
          />
        </div>
      </div>

      <div className="flex-1 overflow-y-auto prism-scroll px-4 py-5">
        <div className="max-w-2xl mx-auto grid grid-cols-3 sm:grid-cols-4 md:grid-cols-5 gap-4">
          {filtered.map((game) => (
            <button
              key={game.packageId}
              onClick={() => {
                soundEngine.click();
                onSelectToast(`${game.name} — ${game.packageId}`);
              }}
              className="btn-3d flex flex-col items-center gap-2 group cursor-pointer"
            >
              <div
                className="relative w-18 h-18 sm:w-20 sm:h-20 rounded-[22px] flex items-center justify-center text-3xl sm:text-4xl overflow-hidden border border-white/25"
                style={{
                  background: `linear-gradient(155deg, ${game.c1} 0%, ${game.c2} 100%)`,
                  boxShadow: '0 8px 18px rgba(0,0,0,0.45), inset 0 2px 1px rgba(255,255,255,0.55)',
                }}
              >
                <div className="absolute top-[5%] left-[10%] right-[10%] h-[34%] rounded-full bg-white/30 pointer-events-none" />
                <span className="relative z-10 drop-shadow-md">{game.emoji}</span>
              </div>
              <span className="text-[12px] font-semibold text-[#E2DCF8] leading-tight text-center line-clamp-2 max-w-[90px]">
                {game.name}
              </span>
            </button>
          ))}
        </div>
      </div>
    </div>
  );
};
