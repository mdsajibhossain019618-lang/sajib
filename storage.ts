/**
 * Persistent storage preserving the exact original Flutter shared_preferences keys
 * (best, points, adventure_level, daily_streak, daily_last_win, daily_reward_claimed,
 * music, sound) plus backward-compatible new fields for stars, inventory, achievements,
 * vibration, reduced effects, tutorial completion, and language.
 */

export type Language = 'en' | 'bn';

export interface Inventory {
  bomb: number;
  shuffle: number;
  undo: number;
  hint: number;
}

export interface SaveState {
  // Original Prism Pop keys preserved
  best: number;
  points: number;
  adventureLevel: number;
  dailyStreak: number;
  dailyLastWin: string;
  dailyRewardClaimed: string;
  music: boolean;
  sound: boolean;

  // Upgraded features
  vibration: boolean;
  reducedFx: boolean;
  tutorialDone: boolean;
  lang: Language;
  levelStars: Record<number, number>;
  inventory: Inventory;
  achievements: string[];
  claimedAchievements: string[];
  totalLinesCleared: number;
  totalGamesPlayed: number;
  bestCombo: number;
}

const DEFAULT_SAVE: SaveState = {
  best: 0,
  points: 120,
  adventureLevel: 1,
  dailyStreak: 0,
  dailyLastWin: '',
  dailyRewardClaimed: '',
  music: true,
  sound: true,
  vibration: true,
  reducedFx: false,
  tutorialDone: false,
  lang: 'en',
  levelStars: {},
  inventory: {
    bomb: 2,
    shuffle: 2,
    undo: 3,
    hint: 3,
  },
  achievements: [],
  claimedAchievements: [],
  totalLinesCleared: 0,
  totalGamesPlayed: 0,
  bestCombo: 1,
};

function safeGet(key: string): string | null {
  try {
    return window.localStorage.getItem(key);
  } catch {
    return null;
  }
}

function safeSet(key: string, value: string): void {
  try {
    window.localStorage.setItem(key, value);
  } catch {
    // Ignore storage quota errors
  }
}

export function loadSaveState(): SaveState {
  const num = (k: string, fb: number) => {
    const v = safeGet(k);
    if (v === null) return fb;
    const n = Number(v);
    return Number.isFinite(n) ? n : fb;
  };
  const bool = (k: string, fb: boolean) => {
    const v = safeGet(k);
    if (v === null) return fb;
    return v === 'true';
  };
  const json = <T,>(k: string, fb: T): T => {
    const v = safeGet(k);
    if (!v) return fb;
    try {
      return JSON.parse(v) as T;
    } catch {
      return fb;
    }
  };

  return {
    best: num('best', DEFAULT_SAVE.best),
    points: num('points', DEFAULT_SAVE.points),
    adventureLevel: Math.max(1, num('adventure_level', DEFAULT_SAVE.adventureLevel)),
    dailyStreak: num('daily_streak', DEFAULT_SAVE.dailyStreak),
    dailyLastWin: safeGet('daily_last_win') ?? DEFAULT_SAVE.dailyLastWin,
    dailyRewardClaimed: safeGet('daily_reward_claimed') ?? DEFAULT_SAVE.dailyRewardClaimed,
    music: bool('music', DEFAULT_SAVE.music),
    sound: bool('sound', DEFAULT_SAVE.sound),
    vibration: bool('vibration', DEFAULT_SAVE.vibration),
    reducedFx: bool('reduced_fx', DEFAULT_SAVE.reducedFx),
    tutorialDone: bool('tutorial_done', DEFAULT_SAVE.tutorialDone),
    lang: (safeGet('lang') === 'bn' ? 'bn' : 'en') as Language,
    levelStars: json<Record<number, number>>('level_stars', {}),
    inventory: { ...DEFAULT_SAVE.inventory, ...json<Partial<Inventory>>('inventory', {}) },
    achievements: json<string[]>('achievements', []),
    claimedAchievements: json<string[]>('claimed_achievements', []),
    totalLinesCleared: num('total_lines_cleared', 0),
    totalGamesPlayed: num('total_games_played', 0),
    bestCombo: Math.max(1, num('best_combo', 1)),
  };
}

export function persistSaveState(state: SaveState): void {
  safeSet('best', String(state.best));
  safeSet('points', String(state.points));
  safeSet('adventure_level', String(state.adventureLevel));
  safeSet('daily_streak', String(state.dailyStreak));
  safeSet('daily_last_win', state.dailyLastWin);
  safeSet('daily_reward_claimed', state.dailyRewardClaimed);
  safeSet('music', String(state.music));
  safeSet('sound', String(state.sound));
  safeSet('vibration', String(state.vibration));
  safeSet('reduced_fx', String(state.reducedFx));
  safeSet('tutorial_done', String(state.tutorialDone));
  safeSet('lang', state.lang);
  safeSet('level_stars', JSON.stringify(state.levelStars));
  safeSet('inventory', JSON.stringify(state.inventory));
  safeSet('achievements', JSON.stringify(state.achievements));
  safeSet('claimed_achievements', JSON.stringify(state.claimedAchievements));
  safeSet('total_lines_cleared', String(state.totalLinesCleared));
  safeSet('total_games_played', String(state.totalGamesPlayed));
  safeSet('best_combo', String(state.bestCombo));
}
