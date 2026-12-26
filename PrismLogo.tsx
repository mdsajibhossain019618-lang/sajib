import React from 'react';
import { BLOCK_PALETTE } from '../design/tokens';

interface GlossyTileProps {
  colorIndex: number;
  size?: number | string;
  ice?: number;
  popping?: boolean;
  landing?: boolean;
  dim?: boolean;
  targetGlow?: boolean;
  className?: string;
}

/**
 * 3D Glossy Crystal Block tile with top specular highlight, beveled edges,
 * bottom depth lip, and optional frosted ice crystal overlay.
 */
export const GlossyTile: React.FC<GlossyTileProps> = ({
  colorIndex,
  size = '100%',
  ice = 0,
  popping = false,
  landing = false,
  dim = false,
  targetGlow = false,
  className = '',
}) => {
  const palette = BLOCK_PALETTE[colorIndex % BLOCK_PALETTE.length];
  const dimStyle = typeof size === 'number' ? { width: size, height: size } : undefined;

  return (
    <div
      style={{
        ...dimStyle,
        background: `linear-gradient(155deg, ${palette.light} 0%, ${palette.fill} 45%, ${palette.dark} 100%)`,
        boxShadow: targetGlow
          ? `0 0 14px ${palette.glow}, inset 0 -3px 0 rgba(0,0,0,0.34), inset 0 2px 1px rgba(255,255,255,0.65)`
          : `inset 0 -3px 0 rgba(0,0,0,0.34), inset 0 2px 1px rgba(255,255,255,0.58), 0 3px 6px rgba(0,0,0,0.35)`,
      }}
      className={[
        'relative rounded-[7px] overflow-hidden select-none w-full h-full',
        popping ? 'animate-cell-pop' : '',
        landing ? 'animate-cell-land' : '',
        dim ? 'opacity-45' : '',
        targetGlow ? 'ring-2 ring-white/90' : '',
        className,
      ].join(' ')}
    >
      {/* Inner crystal facet */}
      <div
        className="absolute inset-[16%] rounded-[3px]"
        style={{
          background: `linear-gradient(145deg, rgba(255,255,255,0.32) 0%, rgba(255,255,255,0.04) 60%, rgba(0,0,0,0.16) 100%)`,
        }}
      />
      {/* Top glossy glass arc */}
      <div
        className="absolute top-[6%] left-[8%] right-[8%] h-[34%] rounded-[5px]"
        style={{
          background: 'linear-gradient(180deg, rgba(255,255,255,0.72) 0%, rgba(255,255,255,0.12) 100%)',
        }}
      />
      {/* Small diagonal sparkle corner */}
      <div className="absolute top-[11%] left-[12%] w-[18%] h-[18%] rounded-full bg-white/85" />

      {/* Frosted Ice Crystal overlay for Level 4+ obstacle */}
      {ice > 0 && (
        <div
          className="absolute inset-0 rounded-[7px] border-2 border-[#C8F4FF]/95 pointer-events-none"
          style={{
            background:
              'linear-gradient(135deg, rgba(220,250,255,0.58) 0%, rgba(120,220,255,0.22) 55%, rgba(255,255,255,0.45) 100%)',
            boxShadow: 'inset 0 0 8px rgba(255,255,255,0.85)',
          }}
        >
          <svg viewBox="0 0 24 24" className="w-full h-full opacity-80">
            <path d="M5 19 L11 11 L15 13 L19 5" stroke="white" strokeWidth="1.6" fill="none" strokeLinecap="round" />
            <path d="M9 5 L12 9" stroke="white" strokeWidth="1.3" strokeLinecap="round" />
          </svg>
        </div>
      )}
    </div>
  );
};

interface PrismLogoProps {
  compact?: boolean;
  className?: string;
}

const ROW_TOP = [
  { ch: 'P', c: 0, tilt: -7 },
  { ch: 'R', c: 1, tilt: 4 },
  { ch: 'I', c: 2, tilt: -4 },
  { ch: 'S', c: 3, tilt: 6 },
  { ch: 'M', c: 4, tilt: -5 },
];

const ROW_BOT = [
  { ch: 'P', c: 5, tilt: -5 },
  { ch: 'O', c: 6, tilt: 5 },
  { ch: 'P', c: 7, tilt: -4 },
];

/**
 * Bold 3D glossy tilting lettermark for PRISM POP with crisp highlight and depth.
 */
export const PrismLogo: React.FC<PrismLogoProps> = ({ compact = false, className = '' }) => {
  const tileSize = compact ? 'w-10 h-11 text-2xl sm:w-11 sm:h-12 sm:text-3xl' : 'w-12 h-14 text-3xl sm:w-16 sm:h-[72px] sm:text-[42px]';

  const renderTile = (item: { ch: string; c: number; tilt: number }, idx: number) => {
    const p = BLOCK_PALETTE[item.c];
    return (
      <div
        key={`${item.ch}-${idx}`}
        style={{
          transform: `rotate(${item.tilt}deg)`,
          background: `linear-gradient(160deg, ${p.light} 0%, ${p.fill} 48%, ${p.dark} 100%)`,
          boxShadow: `0 6px 0 ${p.dark}, 0 12px 22px rgba(0,0,0,0.45), inset 0 2px 1px rgba(255,255,255,0.72)`,
        }}
        className={`relative ${tileSize} rounded-[14px] flex items-center justify-center font-display font-bold text-white border border-white/35 overflow-hidden select-none`}
      >
        {/* Top specular glass shine */}
        <div
          className="absolute top-[5%] left-[7%] right-[7%] h-[38%] rounded-[9px]"
          style={{
            background: 'linear-gradient(180deg, rgba(255,255,255,0.58) 0%, rgba(255,255,255,0.06) 100%)',
          }}
        />
        <span
          className="relative z-10 leading-none"
          style={{
            textShadow: '0 3px 0 rgba(0,0,0,0.34), 0 6px 12px rgba(0,0,0,0.3)',
          }}
        >
          {item.ch}
        </span>
      </div>
    );
  };

  return (
    <div className={`flex flex-col items-center gap-2 sm:gap-2.5 select-none ${className}`}>
      <div className="flex items-center gap-1.5 sm:gap-2">
        {ROW_TOP.map((item, i) => renderTile(item, i))}
      </div>
      <div className="flex items-center gap-2 sm:gap-2.5 -mt-0.5">
        {ROW_BOT.map((item, i) => renderTile(item, i + 10))}
      </div>
    </div>
  );
};
