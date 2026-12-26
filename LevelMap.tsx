import React, { useEffect, useRef } from 'react';
import { ArrowLeft, Lock, Star, Sparkles } from 'lucide-react';
import { DESIGN_TOKENS, getWorldForLevel } from '../design/tokens';
import { isReliefLevel } from '../game/constants';
import { Copy } from '../game/i18n';

interface LevelMapProps {
  highestLevel: number;
  levelStars: Record<number, number>;
  coins: number;
  copy: Copy;
  onSelectLevel: (level: number) => void;
  onBack: () => void;
}

/**
 * Winding 3D Adventure level map:
 * - Current level glows prominently
 * - Cleared levels display 1–3 golden stars
 * - Upcoming levels remain locked
 * - Auto-scrolls directly to the player's current level
 */
export const LevelMap: React.FC<LevelMapProps> = ({
  highestLevel,
  levelStars,
  coins,
  copy,
  onSelectLevel,
  onBack,
}) => {
  const currentRef = useRef<HTMLButtonElement | null>(null);
  // Show up to 20 levels ahead of current unlocked level (unlimited journey!)
  const totalVisible = Math.max(25, Math.ceil((highestLevel + 12) / 5) * 5);

  // Ascending order rendered bottom-to-top like classic Candy/Prism journey maps
  const levels = Array.from({ length: totalVisible }, (_, i) => i + 1);
  const stepY = 104;
  const mapHeight = totalVisible * stepY + 120;

  const getNodePos = (lvl: number) => {
    const idx = lvl - 1;
    // Smooth sine curve oscillating left-right around center 50%
    const xPct = 50 + Math.sin(idx * 0.92) * 28;
    const y = mapHeight - 90 - idx * stepY;
    return { xPct, y };
  };

  useEffect(() => {
    const timer = window.setTimeout(() => {
      currentRef.current?.scrollIntoView({ behavior: 'smooth', block: 'center' });
    }, 180);
    return () => clearTimeout(timer);
  }, [highestLevel]);

  // Build smooth SVG path connecting consecutive level nodes
  const pathSegments = levels
    .map((lvl, i) => {
      const p = getNodePos(lvl);
      const x = (p.xPct / 100) * 360;
      if (i === 0) return `M ${x} ${p.y}`;
      const prev = getNodePos(lvl - 1);
      const px = (prev.xPct / 100) * 360;
      const midY = (prev.y + p.y) / 2;
      return `C ${px} ${midY}, ${x} ${midY}, ${x} ${p.y}`;
    })
    .join(' ');

  return (
    <div className="fixed inset-0 flex flex-col animate-screen-in">
      {/* Top Bar */}
      <div className="safe-top px-4 pb-3 flex items-center justify-between bg-[#140D33]/80 backdrop-blur-md border-b border-white/10 z-20 shrink-0">
        <button
          onClick={onBack}
          className="btn-3d h-11 px-3.5 rounded-2xl bg-[#2B1E66] border border-white/15 flex items-center gap-2 font-display font-semibold text-sm text-white"
          style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
          aria-label={copy.back}
        >
          <ArrowLeft className="w-4 h-4" />
          <span>{copy.back}</span>
        </button>

        <h2 className="font-display text-lg sm:text-xl font-bold text-white tracking-wide">
          {copy.journeyMap}
        </h2>

        <div className="h-11 px-3.5 rounded-2xl bg-[#231954] border border-[#FFDC3C]/35 flex items-center gap-1.5 font-display font-bold text-[#FFDC3C] tabular-nums">
          <span className="w-5 h-5 rounded-full bg-gradient-to-b from-[#FFF199] to-[#D68B00] inline-flex items-center justify-center text-[11px] text-[#4A2800] font-black shadow-sm">
            ★
          </span>
          <span>{coins}</span>
        </div>
      </div>

      {/* Scrollable Winding Path */}
      <div className="flex-1 overflow-y-auto prism-scroll relative">
        <div
          className="relative mx-auto w-full max-w-[420px]"
          style={{ height: `${mapHeight}px` }}
        >
          {/* Curved Winding Road SVG */}
          <svg
            viewBox={`0 0 360 ${mapHeight}`}
            preserveAspectRatio="none"
            className="absolute inset-0 w-full h-full pointer-events-none"
          >
            {/* Outer shadow road */}
            <path
              d={pathSegments}
              fill="none"
              stroke="rgba(8,4,28,0.55)"
              strokeWidth="26"
              strokeLinecap="round"
            />
            {/* Main translucent road */}
            <path
              d={pathSegments}
              fill="none"
              stroke="rgba(255,255,255,0.14)"
              strokeWidth="18"
              strokeLinecap="round"
            />
            {/* Dashed golden centerline */}
            <path
              d={pathSegments}
              fill="none"
              stroke="rgba(255,220,60,0.55)"
              strokeWidth="3.5"
              strokeDasharray="10 12"
              strokeLinecap="round"
            />
          </svg>

          {/* World Zone Markers every 5 levels */}
          {levels
            .filter((lvl) => lvl % 5 === 1)
            .map((lvl) => {
              const world = getWorldForLevel(lvl);
              const pos = getNodePos(lvl);
              return (
                <div
                  key={`world-${lvl}`}
                  className="absolute left-1/2 -translate-x-1/2 pointer-events-none text-center"
                  style={{ top: `${pos.y + 44}px` }}
                >
                  <span
                    className="text-xs font-display font-bold tracking-wider uppercase px-3 py-1 rounded-full bg-[#120C30]/80 border border-white/15"
                    style={{ color: world.accent }}
                  >
                    {world.name}
                  </span>
                </div>
              );
            })}

          {/* Level Nodes */}
          {levels.map((lvl) => {
            const { xPct, y } = getNodePos(lvl);
            const isCurrent = lvl === highestLevel;
            const isUnlocked = lvl <= highestLevel;
            const stars = levelStars[lvl] ?? (lvl < highestLevel ? 1 : 0);
            const relief = isReliefLevel(lvl);

            return (
              <div
                key={lvl}
                className="absolute -translate-x-1/2 -translate-y-1/2 flex flex-col items-center"
                style={{ left: `${xPct}%`, top: `${y}px` }}
              >
                {/* Current level glowing halo */}
                {isCurrent && (
                  <div
                    className="absolute -inset-3 rounded-full animate-gentle-pulse pointer-events-none"
                    style={{
                      background:
                        'radial-gradient(circle, rgba(255,92,168,0.55) 0%, rgba(255,92,168,0) 72%)',
                    }}
                  />
                )}

                <button
                  ref={isCurrent ? currentRef : null}
                  onClick={() => isUnlocked && onSelectLevel(lvl)}
                  disabled={!isUnlocked}
                  className={[
                    'btn-3d relative w-16 h-16 rounded-[22px] flex flex-col items-center justify-center font-display font-bold transition-transform',
                    isCurrent ? 'scale-110 ring-4 ring-[#FFDC3C]/85' : '',
                    !isUnlocked ? 'opacity-70 cursor-not-allowed' : 'cursor-pointer',
                  ].join(' ')}
                  style={{
                    background: isCurrent
                      ? 'linear-gradient(155deg, #FF99C8 0%, #FF5CA8 50%, #C2226E 100%)'
                      : isUnlocked
                      ? relief
                        ? 'linear-gradient(155deg, #88F2E7 0%, #2AD4C4 50%, #12857A 100%)'
                        : 'linear-gradient(155deg, #8AD2FF 0%, #32AAFF 50%, #1365BD 100%)'
                      : 'linear-gradient(155deg, #3D3368 0%, #29214D 100%)',
                    boxShadow: isCurrent
                      ? DESIGN_TOKENS.shadows.btnAccent
                      : isUnlocked
                      ? relief
                        ? '0 6px 0 #0F6E65, 0 10px 20px rgba(0,0,0,0.45), inset 0 2px 0 rgba(255,255,255,0.45)'
                        : DESIGN_TOKENS.shadows.btnPrimary
                      : '0 5px 0 #151030, inset 0 1px 0 rgba(255,255,255,0.12)',
                  }}
                >
                  {/* Specular top gloss */}
                  <div className="absolute top-[6%] left-[12%] right-[12%] h-[32%] rounded-full bg-white/30 pointer-events-none" />

                  {isUnlocked ? (
                    <span className="relative z-10 text-xl leading-none text-white drop-shadow">
                      {lvl}
                    </span>
                  ) : (
                    <Lock className="w-5 h-5 text-white/60 relative z-10" />
                  )}

                  {relief && isUnlocked && (
                    <Sparkles className="w-3.5 h-3.5 text-[#FFF199] absolute -top-1.5 -right-1.5 drop-shadow" />
                  )}
                </button>

                {/* 1–3 Stars underneath unlocked levels */}
                {isUnlocked && (
                  <div className="flex items-center gap-0.5 mt-1.5 bg-[#120C30]/80 px-2 py-0.5 rounded-full border border-white/10">
                    {[1, 2, 3].map((s) => (
                      <Star
                        key={s}
                        className={`w-3.5 h-3.5 ${
                          s <= stars
                            ? 'fill-[#FFDC3C] text-[#FFDC3C]'
                            : 'fill-white/10 text-white/25'
                        }`}
                      />
                    ))}
                  </div>
                )}
              </div>
            );
          })}
        </div>
      </div>
    </div>
  );
};
