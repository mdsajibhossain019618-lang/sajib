import React, { useRef, useState } from 'react';
import { ArrowLeft, Gift } from 'lucide-react';
import { BLOCK_PALETTE, DESIGN_TOKENS } from '../design/tokens';
import { K_SPIN_POINTS, pickSpinIndex, spinTargetDeg } from '../game/constants';
import { soundEngine } from '../game/audio';
import { Copy } from '../game/i18n';

interface SpinWheelProps {
  coins: number;
  copy: Copy;
  onWinCoins: (amount: number) => void;
  onBack: () => void;
}

/**
 * Glossy 8-segment weighted Spin Wheel with exact original prizes:
 * [10, 50, 20, 100, 10, 200, 50, 500].
 */
export const SpinWheel: React.FC<SpinWheelProps> = ({ coins, copy, onWinCoins, onBack }) => {
  const [rotation, setRotation] = useState(0);
  const [spinning, setSpinning] = useState(false);
  const [wonAmount, setWonAmount] = useState<number | null>(null);
  const tickRef = useRef<number | null>(null);

  const handleSpin = () => {
    if (spinning) return;
    soundEngine.click();
    setWonAmount(null);
    setSpinning(true);

    const winIndex = pickSpinIndex();
    const target = spinTargetDeg(rotation, winIndex, 6);
    setRotation(target);

    // Subtle tick sound accelerating/decelerating visually
    let ticks = 0;
    tickRef.current = window.setInterval(() => {
      ticks++;
      if (ticks < 18) soundEngine.spinTick();
    }, 170);

    window.setTimeout(() => {
      if (tickRef.current !== null) {
        clearInterval(tickRef.current);
        tickRef.current = null;
      }
      const reward = K_SPIN_POINTS[winIndex];
      setSpinning(false);
      setWonAmount(reward);
      soundEngine.win();
      onWinCoins(reward);
    }, 3900);
  };

  const segDeg = 360 / K_SPIN_POINTS.length;

  return (
    <div className="fixed inset-0 flex flex-col animate-screen-in">
      <div className="safe-top px-4 pb-3 flex items-center justify-between bg-[#140D33]/75 backdrop-blur-md border-b border-white/10">
        <button
          onClick={() => {
            if (spinning) return;
            soundEngine.click();
            onBack();
          }}
          disabled={spinning}
          className="btn-3d h-11 px-3.5 rounded-2xl bg-[#2B1E66] border border-white/15 flex items-center gap-2 font-display font-semibold text-sm text-white disabled:opacity-50"
          style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
        >
          <ArrowLeft className="w-4 h-4" />
          <span>{copy.back}</span>
        </button>

        <h2 className="font-display text-lg sm:text-xl font-bold text-white flex items-center gap-2">
          <Gift className="w-5 h-5 text-[#FFDC3C]" />
          {copy.spin}
        </h2>

        <div className="h-11 px-3.5 rounded-2xl bg-[#231954] border border-[#FFDC3C]/35 flex items-center gap-1.5 font-display font-bold text-[#FFDC3C] tabular-nums">
          <span>★</span>
          <span>{coins}</span>
        </div>
      </div>

      <div className="flex-1 flex flex-col items-center justify-center px-5 py-6 gap-7 overflow-y-auto">
        <div className="relative w-[290px] h-[290px] sm:w-[330px] sm:h-[330px] flex items-center justify-center">
          {/* Top Pointer Arrow */}
          <div className="absolute -top-3.5 left-1/2 -translate-x-1/2 z-20 drop-shadow-[0_6px_8px_rgba(0,0,0,0.5)]">
            <svg width="40" height="40" viewBox="0 0 40 40">
              <path
                d="M20 38 L5 10 Q20 2 35 10 Z"
                fill="url(#ptrGrad)"
                stroke="#FFFFFF"
                strokeWidth="2.5"
              />
              <defs>
                <linearGradient id="ptrGrad" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="0%" stopColor="#FFF199" />
                  <stop offset="100%" stopColor="#FF9E00" />
                </linearGradient>
              </defs>
            </svg>
          </div>

          {/* Outer Bezel */}
          <div
            className="w-full h-full rounded-full p-3 relative"
            style={{
              background: 'linear-gradient(145deg, #FFF199 0%, #FFAA28 50%, #A95A00 100%)',
              boxShadow: '0 16px 40px rgba(0,0,0,0.6), inset 0 2px 4px rgba(255,255,255,0.75)',
            }}
          >
            {/* Rotating SVG Wheel */}
            <div
              className="w-full h-full rounded-full overflow-hidden relative bg-[#19123B]"
              style={{
                transform: `rotate(${rotation}deg)`,
                transition: spinning ? 'transform 3.8s cubic-bezier(0.14, 0.85, 0.16, 1)' : 'none',
              }}
            >
              <svg viewBox="0 0 200 200" className="w-full h-full">
                {K_SPIN_POINTS.map((pts, i) => {
                  const startAngle = ((i * segDeg - 90) * Math.PI) / 180;
                  const endAngle = (((i + 1) * segDeg - 90) * Math.PI) / 180;
                  const x1 = 100 + 100 * Math.cos(startAngle);
                  const y1 = 100 + 100 * Math.sin(startAngle);
                  const x2 = 100 + 100 * Math.cos(endAngle);
                  const y2 = 100 + 100 * Math.sin(endAngle);
                  const midDeg = (i + 0.5) * segDeg;
                  const p = BLOCK_PALETTE[i % BLOCK_PALETTE.length];

                  return (
                    <g key={i}>
                      <path
                        d={`M 100 100 L ${x1} ${y1} A 100 100 0 0 1 ${x2} ${y2} Z`}
                        fill={p.fill}
                        stroke="rgba(255,255,255,0.45)"
                        strokeWidth="1.5"
                      />
                      <g transform={`rotate(${midDeg} 100 100)`}>
                        <text
                          x="100"
                          y="42"
                          textAnchor="middle"
                          fill="#FFFFFF"
                          fontSize="16"
                          fontWeight="800"
                          style={{
                            fontFamily: 'Fredoka, sans-serif',
                            paintOrder: 'stroke',
                            stroke: 'rgba(0,0,0,0.4)',
                            strokeWidth: '3px',
                          }}
                        >
                          {pts}
                        </text>
                        <circle cx="100" cy="20" r="4" fill="#FFF199" />
                      </g>
                    </g>
                  );
                })}
              </svg>
            </div>

            {/* Center Cap */}
            <div
              className="absolute top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 w-16 h-16 rounded-full flex items-center justify-center border-4 border-white font-display font-bold text-xs text-white"
              style={{
                background: 'linear-gradient(150deg, #AA64FF 0%, #3E2785 100%)',
                boxShadow: '0 6px 14px rgba(0,0,0,0.5), inset 0 2px 3px rgba(255,255,255,0.5)',
              }}
            >
              PRISM
            </div>
          </div>
        </div>

        {/* Reward Announcement */}
        <div className="min-h-[44px] flex items-center justify-center">
          {wonAmount !== null && (
            <div className="animate-logo-bounce px-6 py-2 rounded-2xl bg-[#FFDC3C]/20 border border-[#FFDC3C]/50 font-display text-2xl font-bold text-[#FFDC3C] tabular-nums">
              +{wonAmount} Coins!
            </div>
          )}
        </div>

        <button
          onClick={handleSpin}
          disabled={spinning}
          className="btn-3d gloss-sweep relative overflow-hidden h-14 min-w-[230px] px-8 rounded-[20px] font-display text-lg font-bold text-[#3B2100] disabled:opacity-65 cursor-pointer"
          style={{
            background: 'linear-gradient(180deg, #FFF199 0%, #FFDC3C 45%, #FFA210 100%)',
            boxShadow: DESIGN_TOKENS.shadows.btnGold,
          }}
        >
          {spinning ? copy.spinning : copy.spinNow}
        </button>
      </div>
    </div>
  );
};
