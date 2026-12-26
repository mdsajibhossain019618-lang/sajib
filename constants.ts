/**
 * Core Prism Pop constants & formulas ported faithfully from lib/game.dart
 * so gameplay balance, shapes, colors, spin weights, and level progression
 * match the live Play Store app.
 */

export const BOARD_SIZE = 8;
export const GAME_OVER_EMPTY_LIMIT = 12;

export interface Point {
  x: number;
  y: number;
}

export interface Piece {
  id: string;
  cells: Point[];
  color: number; // 0..7 index into BLOCK_PALETTE
}

export type GameMode = 'adventure' | 'classic';
export type Screen = 'splash' | 'home' | 'map' | 'game' | 'spin' | 'moreGames';

/** Exact 16 block shapes from lib/game.dart kShapes */
export const K_SHAPES: Point[][] = [
  [{ x: 0, y: 0 }],
  [{ x: 0, y: 0 }, { x: 1, y: 0 }],
  [{ x: 0, y: 0 }, { x: 0, y: 1 }],
  [{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 2, y: 0 }],
  [{ x: 0, y: 0 }, { x: 0, y: 1 }, { x: 0, y: 2 }],
  [{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 0, y: 1 }, { x: 1, y: 1 }],
  [{ x: 0, y: 0 }, { x: 0, y: 1 }, { x: 0, y: 2 }, { x: 1, y: 2 }],
  [{ x: 1, y: 0 }, { x: 1, y: 1 }, { x: 1, y: 2 }, { x: 0, y: 2 }],
  [{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 2, y: 0 }, { x: 1, y: 1 }],
  [{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 2, y: 0 }, { x: 3, y: 0 }],
  [{ x: 0, y: 0 }, { x: 0, y: 1 }, { x: 0, y: 2 }, { x: 0, y: 3 }],
  [{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 2, y: 0 }, { x: 0, y: 1 }, { x: 1, y: 1 }, { x: 2, y: 1 }],
  [{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 0, y: 1 }, { x: 1, y: 1 }, { x: 0, y: 2 }, { x: 1, y: 2 }],
  [{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 1, y: 1 }, { x: 2, y: 1 }],
  [{ x: 1, y: 0 }, { x: 2, y: 0 }, { x: 0, y: 1 }, { x: 1, y: 1 }],
  [
    { x: 0, y: 0 }, { x: 1, y: 0 }, { x: 2, y: 0 },
    { x: 0, y: 1 }, { x: 1, y: 1 }, { x: 2, y: 1 },
    { x: 0, y: 2 }, { x: 1, y: 2 }, { x: 2, y: 2 },
  ],
];

/** Exact Spin Wheel prizes & weights from lib/game.dart */
export const K_SPIN_POINTS = [10, 50, 20, 100, 10, 200, 50, 500];
export const K_SPIN_WEIGHTS = [30, 15, 25, 10, 30, 5, 15, 2];

export function tenLevelProgress(level: number, levelFraction: number): number {
  const inCycle = level % 10;
  const clamped = Math.max(0, Math.min(1, levelFraction));
  return Math.max(0, Math.min(1, (inCycle + clamped) / 10));
}

export function isReliefLevel(level: number): boolean {
  // After a tough level, every 5th+1 breather level softens slightly
  return level > 5 && level % 5 === 1;
}

export function shapeWeightsForLevel(level: number): number[] {
  const tiers = [
    [4, 6, 6, 6, 6, 6, 4, 4, 4, 2, 2, 1, 1, 3, 3, 0],
    [4, 6, 6, 6, 6, 6, 4, 4, 4, 2, 2, 1, 1, 3, 3, 1],
    [3, 5, 5, 5, 5, 6, 5, 5, 5, 3, 3, 2, 2, 4, 4, 1],
    [3, 5, 5, 5, 5, 6, 5, 5, 5, 3, 3, 2, 2, 4, 4, 2],
    [2, 4, 4, 5, 5, 5, 6, 6, 5, 4, 4, 3, 3, 4, 4, 2],
    [2, 4, 4, 5, 5, 5, 6, 6, 5, 4, 4, 3, 3, 4, 4, 3],
    [1, 3, 3, 4, 4, 4, 6, 6, 6, 5, 5, 5, 5, 5, 5, 3],
    [1, 3, 3, 4, 4, 4, 6, 6, 6, 5, 5, 5, 5, 5, 5, 4],
    [1, 2, 2, 3, 3, 4, 6, 6, 6, 6, 6, 6, 6, 5, 5, 4],
    [1, 1, 1, 2, 2, 3, 6, 6, 6, 7, 7, 7, 7, 5, 5, 5],
  ];
  const effectiveLevel = isReliefLevel(level) ? Math.max(1, level - 3) : level;
  if (effectiveLevel <= tiers.length) return [...tiers[effectiveLevel - 1]];
  const extra = effectiveLevel - tiers.length;
  const base = tiers[tiers.length - 1];
  return base.map((w, i) => {
    const len = K_SHAPES[i].length;
    if (len >= 6) return w + extra * 2;
    if (len >= 4) return w + extra;
    return Math.max(1, w - Math.floor(extra / 5));
  });
}

export function adventureTargetLines(level: number): number {
  const safe = Math.max(1, level);
  const base = 3 + Math.min(7, Math.floor((safe - 1) / 2));
  return isReliefLevel(safe) ? Math.max(3, base - 1) : base;
}

export function adventureMovesLimit(level: number): number {
  // Generous move budget for 3-star scoring; classic mode has unlimited moves
  const lines = adventureTargetLines(level);
  return 16 + lines * 4;
}

export function pickSpinIndex(rng: () => number = Math.random): number {
  const total = K_SPIN_WEIGHTS.reduce((a, b) => a + b, 0);
  let roll = Math.floor(rng() * total);
  for (let i = 0; i < K_SPIN_WEIGHTS.length; i++) {
    roll -= K_SPIN_WEIGHTS[i];
    if (roll < 0) return i;
  }
  return K_SPIN_WEIGHTS.length - 1;
}

export function spinTargetDeg(currentDeg: number, index: number, fullTurns = 5): number {
  const seg = 360 / K_SPIN_POINTS.length;
  const centerAngle = (index + 0.5) * seg;
  const desired = (360 - centerAngle) % 360;
  const base = Math.ceil(currentDeg / 360) * 360 + fullTurns * 360;
  return base + desired;
}

export function getPieceDimensions(piece: Piece): { width: number; height: number } {
  let maxX = 0;
  let maxY = 0;
  for (const c of piece.cells) {
    if (c.x > maxX) maxX = c.x;
    if (c.y > maxY) maxY = c.y;
  }
  return { width: maxX + 1, height: maxY + 1 };
}

export function dayKey(date: Date = new Date()): string {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function nextDailyStreak(lastWin: string, streak: number, today: Date = new Date()): number {
  const todayStr = dayKey(today);
  if (lastWin === todayStr) return streak < 1 ? 1 : streak;
  const yesterday = new Date(today);
  yesterday.setDate(yesterday.getDate() - 1);
  return lastWin === dayKey(yesterday) ? streak + 1 : 1;
}

export const SHOP_ITEMS = [
  { id: 'bomb_pack', icon: 'bomb', titleEn: 'Bomb ×2', titleBn: 'বোমা ×২', descEn: 'Blast 5 cells in a plus shape', descBn: 'প্লাস আকারে ৫টি ঘর ভাঙুন', price: 80, kind: 'bomb' as const, amount: 2 },
  { id: 'shuffle_pack', icon: 'shuffle', titleEn: 'Shuffle ×2', titleBn: 'শাফেল ×২', descEn: 'Deal 3 fresh playable pieces', descBn: 'নতুন ৩টি বসানো যায় এমন পিস আনুন', price: 60, kind: 'shuffle' as const, amount: 2 },
  { id: 'undo_pack', icon: 'undo', titleEn: 'Undo ×3', titleBn: 'আনডু ×৩', descEn: 'Rewind your previous move', descBn: 'আগের চালটি ফিরিয়ে নিন', price: 50, kind: 'undo' as const, amount: 3 },
  { id: 'hint_pack', icon: 'hint', titleEn: 'Hint ×3', titleBn: 'হিন্ট ×৩', descEn: 'Highlight the smartest placement', descBn: 'সেরা চালটি বোর্ডে দেখিয়ে দেবে', price: 45, kind: 'hint' as const, amount: 3 },
  { id: 'starter_bundle', icon: 'bundle', titleEn: 'Prism Bundle', titleBn: 'প্রিজম বান্ডেল', descEn: '2 Bomb · 2 Shuffle · 3 Undo · 3 Hint', descBn: '২ বোমা · ২ শাফেল · ৩ আনডু · ৩ হিন্ট', price: 180, kind: 'bundle' as const, amount: 1 },
];

export const DAILY_REWARD_DAYS = [
  { day: 1, coins: 30, label: '30' },
  { day: 2, coins: 45, label: '45' },
  { day: 3, coins: 60, label: '60' },
  { day: 4, coins: 80, label: '80' },
  { day: 5, coins: 100, label: '100' },
  { day: 6, coins: 120, label: '120' },
  { day: 7, coins: 200, label: '200 + 1 Bomb' },
];

export interface AchievementDef {
  id: string;
  titleEn: string;
  titleBn: string;
  descEn: string;
  descBn: string;
  reward: number;
  icon: 'trophy' | 'star' | 'flame' | 'zap' | 'crown' | 'sparkles';
}

export const ACHIEVEMENTS: AchievementDef[] = [
  { id: 'first_clear', titleEn: 'First Pop', titleBn: 'প্রথম পপ', descEn: 'Complete Adventure Level 1', descBn: 'অ্যাডভেঞ্চার লেভেল ১ শেষ করুন', reward: 25, icon: 'star' },
  { id: 'level_5', titleEn: 'Prism Explorer', titleBn: 'প্রিজম অভিযাত্রী', descEn: 'Reach Level 5 on the map', descBn: 'ম্যাপে লেভেল ৫-এ পৌঁছান', reward: 50, icon: 'sparkles' },
  { id: 'level_10', titleEn: 'Crystal Master', titleBn: 'ক্রিস্টাল মাস্টার', descEn: 'Reach Level 10 in Adventure', descBn: 'অ্যাডভেঞ্চারে লেভেল ১০-এ পৌঁছান', reward: 100, icon: 'crown' },
  { id: 'score_500', titleEn: 'High Scorer', titleBn: 'সেরা স্কোরার', descEn: 'Score 500 points in a run', descBn: 'এক খেলায় ৫০০ স্কোর করুন', reward: 40, icon: 'trophy' },
  { id: 'combo_3', titleEn: 'Chain Breaker', titleBn: 'কম্বো মাস্টার', descEn: 'Hit a 3× combo or higher', descBn: 'একসাথে ৩× বা তার বেশি কম্বো করুন', reward: 60, icon: 'zap' },
  { id: 'streak_3', titleEn: 'Dedicated Player', titleBn: 'নিয়মিত খেলোয়াড়', descEn: 'Keep a 3-day victory streak', descBn: 'টানা ৩ দিন জিতে স্ট্রিক রাখুন', reward: 75, icon: 'flame' },
];
