import React, { useEffect, useImperativeHandle, useRef, forwardRef } from 'react';
import { BLOCK_PALETTE } from '../design/tokens';

interface Particle {
  x: number;
  y: number;
  vx: number;
  vy: number;
  size: number;
  color: string;
  alpha: number;
  life: number;
  maxLife: number;
  gravity: number;
  rot: number;
  vrot: number;
  shape: 'rect' | 'diamond' | 'circle';
}

export interface EffectsHandle {
  burstAt: (x: number, y: number, colorIndex: number, count?: number) => void;
  confetti: () => void;
  bombWave: (x: number, y: number) => void;
}

interface EffectsLayerProps {
  reducedFx?: boolean;
}

/**
 * Lightweight 60fps Canvas overlay for block pop bursts, bomb shockwaves, and win confetti.
 * Respects reduced-FX mode for older phones.
 */
export const EffectsLayer = forwardRef<EffectsHandle, EffectsLayerProps>(
  ({ reducedFx = false }, ref) => {
    const canvasRef = useRef<HTMLCanvasElement | null>(null);
    const particlesRef = useRef<Particle[]>([]);
    const rafRef = useRef<number | null>(null);

    const ensureLoop = () => {
      if (rafRef.current !== null) return;
      let lastTime = performance.now();

      const tick = (now: number) => {
        const dt = Math.min(0.05, (now - lastTime) / 1000);
        lastTime = now;

        const canvas = canvasRef.current;
        if (!canvas) {
          rafRef.current = null;
          return;
        }
        const ctx = canvas.getContext('2d');
        if (!ctx) {
          rafRef.current = null;
          return;
        }

        const w = canvas.width;
        const h = canvas.height;
        ctx.clearRect(0, 0, w, h);

        const next: Particle[] = [];
        for (const p of particlesRef.current) {
          p.life += dt;
          if (p.life >= p.maxLife) continue;
          p.vy += p.gravity * dt;
          p.x += p.vx * dt;
          p.y += p.vy * dt;
          p.rot += p.vrot * dt;
          p.alpha = 1 - p.life / p.maxLife;

          ctx.save();
          ctx.globalAlpha = Math.max(0, p.alpha);
          ctx.translate(p.x, p.y);
          ctx.rotate(p.rot);
          ctx.fillStyle = p.color;

          if (p.shape === 'rect') {
            ctx.fillRect(-p.size / 2, -p.size / 3, p.size, p.size * 0.66);
          } else if (p.shape === 'diamond') {
            ctx.beginPath();
            ctx.moveTo(0, -p.size / 1.4);
            ctx.lineTo(p.size / 1.4, 0);
            ctx.lineTo(0, p.size / 1.4);
            ctx.lineTo(-p.size / 1.4, 0);
            ctx.closePath();
            ctx.fill();
          } else {
            ctx.beginPath();
            ctx.arc(0, 0, p.size / 2, 0, Math.PI * 2);
            ctx.fill();
          }
          ctx.restore();
          next.push(p);
        }

        particlesRef.current = next;
        if (next.length > 0) {
          rafRef.current = requestAnimationFrame(tick);
        } else {
          rafRef.current = null;
        }
      };

      rafRef.current = requestAnimationFrame(tick);
    };

    useEffect(() => {
      const resize = () => {
        const canvas = canvasRef.current;
        if (!canvas) return;
        const dpr = Math.min(window.devicePixelRatio || 1, 2);
        canvas.width = window.innerWidth * dpr;
        canvas.height = window.innerHeight * dpr;
        canvas.style.width = `${window.innerWidth}px`;
        canvas.style.height = `${window.innerHeight}px`;
        const ctx = canvas.getContext('2d');
        if (ctx) ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      };
      resize();
      window.addEventListener('resize', resize);
      return () => {
        window.removeEventListener('resize', resize);
        if (rafRef.current !== null) cancelAnimationFrame(rafRef.current);
      };
    }, []);

    useImperativeHandle(ref, () => ({
      burstAt(x: number, y: number, colorIndex: number, count = 10) {
        const actualCount = reducedFx ? Math.max(4, Math.floor(count / 2)) : count;
        const palette = BLOCK_PALETTE[colorIndex % BLOCK_PALETTE.length];
        const colors = [palette.fill, palette.light, '#FFFFFF'];
        for (let i = 0; i < actualCount; i++) {
          const angle = Math.random() * Math.PI * 2;
          const speed = 90 + Math.random() * 210;
          particlesRef.current.push({
            x,
            y,
            vx: Math.cos(angle) * speed,
            vy: Math.sin(angle) * speed - 60,
            size: 5 + Math.random() * 7,
            color: colors[i % colors.length],
            alpha: 1,
            life: 0,
            maxLife: 0.48 + Math.random() * 0.28,
            gravity: 460,
            rot: Math.random() * Math.PI,
            vrot: (Math.random() - 0.5) * 10,
            shape: i % 2 === 0 ? 'diamond' : 'circle',
          });
        }
        ensureLoop();
      },
      bombWave(x: number, y: number) {
        const count = reducedFx ? 16 : 36;
        for (let i = 0; i < count; i++) {
          const angle = (Math.PI * 2 * i) / count + (Math.random() - 0.5) * 0.2;
          const speed = 150 + Math.random() * 260;
          particlesRef.current.push({
            x,
            y,
            vx: Math.cos(angle) * speed,
            vy: Math.sin(angle) * speed,
            size: 7 + Math.random() * 9,
            color: i % 3 === 0 ? '#FF5C5C' : i % 3 === 1 ? '#FFDC3C' : '#FFFFFF',
            alpha: 1,
            life: 0,
            maxLife: 0.55 + Math.random() * 0.3,
            gravity: 240,
            rot: Math.random() * Math.PI,
            vrot: (Math.random() - 0.5) * 14,
            shape: 'diamond',
          });
        }
        ensureLoop();
      },
      confetti() {
        const count = reducedFx ? 32 : 85;
        const w = window.innerWidth;
        const h = window.innerHeight;
        for (let i = 0; i < count; i++) {
          const p = BLOCK_PALETTE[i % BLOCK_PALETTE.length];
          const fromLeft = i % 2 === 0;
          particlesRef.current.push({
            x: fromLeft ? w * 0.18 : w * 0.82,
            y: h * 0.42,
            vx: (fromLeft ? 1 : -1) * (120 + Math.random() * 280),
            vy: -260 - Math.random() * 340,
            size: 7 + Math.random() * 8,
            color: p.fill,
            alpha: 1,
            life: 0,
            maxLife: 1.5 + Math.random() * 0.9,
            gravity: 440,
            rot: Math.random() * Math.PI,
            vrot: (Math.random() - 0.5) * 12,
            shape: i % 3 === 0 ? 'diamond' : 'rect',
          });
        }
        ensureLoop();
      },
    }));

    return (
      <canvas
        ref={canvasRef}
        className="fixed inset-0 pointer-events-none z-50"
        aria-hidden="true"
      />
    );
  }
);

EffectsLayer.displayName = 'EffectsLayer';
