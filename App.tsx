import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  Award,
  Bomb,
  ChevronRight,
  Download,
  Gift,
  Hand,
  Lightbulb,
  Map as MapIcon,
  Music,
  Pause,
  Play,
  RotateCcw,
  Settings,
  ShoppingBag,
  Shuffle,
  Snowflake,
  Sparkles,
  Undo2,
  VolumeX,
  X,
} from 'lucide-react';
import { BLOCK_PALETTE, DESIGN_TOKENS, getWorldForLevel } from './design/tokens';
import {
  adventureMovesLimit,
  adventureTargetLines,
  BOARD_SIZE,
  DAILY_REWARD_DAYS,
  dayKey,
  GAME_OVER_EMPTY_LIMIT,
  GameMode,
  getPieceDimensions,
  isReliefLevel,
  nextDailyStreak,
  Piece,
  Screen,
  SHOP_ITEMS,
  tenLevelProgress,
} from './game/constants';
import {
  anyTrayPieceFits,
  BoardGrid,
  bombCells,
  canPlaceOnBoard,
  cloneBoard,
  countIceOnBoard,
  createEmptyBoard,
  createSeededRng,
  dealPlayableTray,
  emptyCellCount,
  findBestHint,
  generateAdventureBoard,
  getFullLinesAfterPlacement,
  HintSuggestion,
} from './game/engine';
import { soundEngine } from './game/audio';
import { loadSaveState, persistSaveState, SaveState } from './game/storage';
import { getCopy } from './game/i18n';
import { MORE_GAMES } from './data/moreGames';
import { GlossyTile, PrismLogo } from './components/PrismLogo';
import { EffectsHandle, EffectsLayer } from './components/EffectsLayer';
import { LevelMap } from './components/LevelMap';
import { SpinWheel } from './components/SpinWheel';
import { MoreGamesView } from './components/MoreGamesView';
import {
  DailyRewardModal,
  ExitConfirmModal,
  LoseModal,
  MedalsModal,
  OfflineModal,
  PauseModal,
  PrivacyModal,
  SettingsModal,
  ShopModal,
  WinModal,
} from './components/Modals';

interface Snapshot {
  board: BoardGrid;
  tray: (Piece | null)[];
  score: number;
  linesCleared: number;
  movesLeft: number;
  combo: number;
}

interface FloatText {
  id: number;
  text: string;
  x: number;
  y: number;
  color: string;
}

type ModalType =
  | null
  | 'pause'
  | 'settings'
  | 'privacy'
  | 'daily'
  | 'shop'
  | 'medals'
  | 'win'
  | 'lose'
  | 'offline'
  | 'exit';

export default function App() {
  const [save, setSave] = useState<SaveState>(() => loadSaveState());
  const copy = useMemo(() => getCopy(save.lang), [save.lang]);

  const [screen, setScreen] = useState<Screen>('splash');
  const [splashProgress, setSplashProgress] = useState(0);
  const [modal, setModal] = useState<ModalType>(null);
  const [toast, setToast] = useState<string | null>(null);
  const [adOverlay, setAdOverlay] = useState<string | null>(null);
  const [downloadingZip, setDownloadingZip] = useState(false);

  // Active game state
  const [mode, setMode] = useState<GameMode>('adventure');
  const [currentLevel, setCurrentLevel] = useState(1);
  const [board, setBoard] = useState<BoardGrid>(() => createEmptyBoard());
  const [tray, setTray] = useState<(Piece | null)[]>([null, null, null]);
  const [score, setScore] = useState(0);
  const [linesCleared, setLinesCleared] = useState(0);
  const [targetLines, setTargetLines] = useState(3);
  const [movesLeft, setMovesLeft] = useState(28);
  const [combo, setCombo] = useState(0);
  const [history, setHistory] = useState<Snapshot[]>([]);
  const [secondChanceUsed, setSecondChanceUsed] = useState(false);
  const [winStars, setWinStars] = useState(3);
  const [winCoins, setWinCoins] = useState(40);

  // Interactive visual feedback state
  const [selectedTrayIdx, setSelectedTrayIdx] = useState<number | null>(null);
  const [dragState, setDragState] = useState<{
    trayIdx: number;
    x: number;
    y: number;
    hoverRow: number | null;
    hoverCol: number | null;
  } | null>(null);
  const [bombMode, setBombMode] = useState(false);
  const [bombHover, setBombHover] = useState<{ r: number; c: number } | null>(null);
  const [hint, setHint] = useState<HintSuggestion | null>(null);
  const [clearingCells, setClearingCells] = useState<Set<string>>(new Set());
  const [landingCells, setLandingCells] = useState<Set<string>>(new Set());
  const [shaking, setShaking] = useState(false);
  const [floatTexts, setFloatTexts] = useState<FloatText[]>([]);
  const [bgFailed, setBgFailed] = useState(false);
  const [iconFailed, setIconFailed] = useState(false);

  const boardRef = useRef<HTMLDivElement | null>(null);
  const effectsRef = useRef<EffectsHandle | null>(null);
  const timersRef = useRef<number[]>([]);
  const floatIdRef = useRef(1);
  const levelRngRef = useRef<() => number>(Math.random);

  const clearTimers = useCallback(() => {
    for (const id of timersRef.current) clearTimeout(id);
    timersRef.current = [];
  }, []);

  const schedule = useCallback((fn: () => void, ms: number) => {
    const id = window.setTimeout(() => {
      timersRef.current = timersRef.current.filter((t) => t !== id);
      fn();
    }, ms);
    timersRef.current.push(id);
    return id;
  }, []);

  // Sync save state to localStorage + audio settings
  const updateSave = useCallback((updater: Partial<SaveState> | ((prev: SaveState) => SaveState)) => {
    setSave((prev) => {
      const next = typeof updater === 'function' ? updater(prev) : { ...prev, ...updater };
      persistSaveState(next);
      return next;
    });
  }, []);

  useEffect(() => {
    soundEngine.soundOn = save.sound;
    soundEngine.musicOn = save.music;
    soundEngine.vibrationOn = save.vibration;
    soundEngine.bindAutoUnlock();
    if (save.music) {
      soundEngine.unlock();
    }
  }, [save.sound, save.music, save.vibration]);

  // Pause audio when tab goes hidden
  useEffect(() => {
    const onVisibility = () => {
      if (document.hidden) soundEngine.stopMusic();
      else if (save.music) soundEngine.startMusic();
    };
    const onOffline = () => setModal((m) => m ?? 'offline');
    document.addEventListener('visibilitychange', onVisibility);
    window.addEventListener('offline', onOffline);
    return () => {
      document.removeEventListener('visibilitychange', onVisibility);
      window.removeEventListener('offline', onOffline);
      soundEngine.stopMusic();
      clearTimers();
    };
  }, [save.music, clearTimers]);

  // Splash animation (≤ 2 seconds)
  useEffect(() => {
    if (screen !== 'splash') return;
    let pct = 0;
    const iv = window.setInterval(() => {
      pct = Math.min(100, pct + 8);
      setSplashProgress(pct);
      if (pct >= 100) {
        clearInterval(iv);
        setScreen('home');
      }
    }, 115);
    return () => clearInterval(iv);
  }, [screen]);

  const showToast = useCallback(
    (msg: string) => {
      setToast(msg);
      schedule(() => setToast((cur) => (cur === msg ? null : cur)), 2400);
    },
    [schedule]
  );

  const handleDownloadAndroidZip = useCallback(async () => {
    if (downloadingZip) return;
    setDownloadingZip(true);
    soundEngine.click();
    try {
      const res = await fetch('/api/download-android-zip');
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const blob = await res.blob();
      const url = URL.createObjectURL(blob);
      const link = document.createElement('a');
      link.href = url;
      link.download = 'prism_pop_android_v1.0.8.zip';
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.setTimeout(() => URL.revokeObjectURL(url), 4000);
      soundEngine.coin();
      showToast(copy.zipReady);
    } catch {
      soundEngine.invalid();
      showToast(copy.zipError);
    } finally {
      setDownloadingZip(false);
    }
  }, [downloadingZip, copy.zipReady, copy.zipError, showToast]);

  const spawnFloatText = useCallback(
    (text: string, x: number, y: number, color = '#FFDC3C') => {
      const id = floatIdRef.current++;
      setFloatTexts((prev) => [...prev, { id, text, x, y, color }]);
      schedule(() => {
        setFloatTexts((prev) => prev.filter((f) => f.id !== id));
      }, 980);
    },
    [schedule]
  );

  const triggerShake = useCallback(() => {
    soundEngine.invalid();
    setShaking(false);
    requestAnimationFrame(() => {
      setShaking(true);
      schedule(() => setShaking(false), 340);
    });
  }, [schedule]);

  const evaluateAchievements = useCallback(
    (stats: { levelReached: number; scoreRun: number; comboHit: number; streak: number }) => {
      updateSave((prev) => {
        const unlocked = new Set(prev.achievements);
        if (stats.levelReached >= 2) unlocked.add('first_clear');
        if (stats.levelReached >= 5) unlocked.add('level_5');
        if (stats.levelReached >= 10) unlocked.add('level_10');
        if (stats.scoreRun >= 500) unlocked.add('score_500');
        if (stats.comboHit >= 3) unlocked.add('combo_3');
        if (stats.streak >= 3) unlocked.add('streak_3');
        return {
          ...prev,
          achievements: Array.from(unlocked),
          bestCombo: Math.max(prev.bestCombo, stats.comboHit),
        };
      });
    },
    [updateSave]
  );

  // Start or restart a level/run
  const startGame = useCallback(
    (newMode: GameMode, levelNum = save.adventureLevel) => {
      clearTimers();
      soundEngine.unlock();
      soundEngine.click();
      setMode(newMode);
      setCurrentLevel(levelNum);
      setScore(0);
      setLinesCleared(0);
      setCombo(0);
      setHistory([]);
      setSelectedTrayIdx(null);
      setDragState(null);
      setBombMode(false);
      setBombHover(null);
      setHint(null);
      setClearingCells(new Set());
      setLandingCells(new Set());
      setSecondChanceUsed(false);
      setModal(null);

      if (newMode === 'adventure') {
        const { board: initialBoard } = generateAdventureBoard(levelNum);
        const rng = createSeededRng(levelNum * 313 + 7);
        levelRngRef.current = rng;
        const isTut = levelNum === 1 && !save.tutorialDone;
        const initialTray = dealPlayableTray(initialBoard, levelNum, rng, isTut);
        setBoard(initialBoard);
        setTray(initialTray);
        setTargetLines(adventureTargetLines(levelNum));
        setMovesLeft(adventureMovesLimit(levelNum));
      } else {
        levelRngRef.current = Math.random;
        const empty = createEmptyBoard();
        setBoard(empty);
        setTray(dealPlayableTray(empty, 1, Math.random, false));
        setTargetLines(0);
        setMovesLeft(999);
      }

      updateSave((prev) => ({ ...prev, totalGamesPlayed: prev.totalGamesPlayed + 1 }));
      setScreen('game');
    },
    [clearTimers, save.adventureLevel, save.tutorialDone, updateSave]
  );

  // Helper to convert pointer coordinates into board (row, col)
  const getBoardCellAt = useCallback(
    (clientX: number, clientY: number, piece?: Piece | null): { r: number; c: number } | null => {
      const el = boardRef.current;
      if (!el) return null;
      const rect = el.getBoundingClientRect();
      const pad = 8;
      const innerW = rect.width - pad * 2;
      const innerH = rect.height - pad * 2;
      const cellW = innerW / BOARD_SIZE;
      const cellH = innerH / BOARD_SIZE;
      const localX = clientX - rect.left - pad;
      const localY = clientY - rect.top - pad;
      if (localX < -cellW * 0.6 || localY < -cellH * 0.6 || localX > innerW + cellW * 0.6 || localY > innerH + cellH * 0.6) {
        return null;
      }

      let offsetC = 0;
      let offsetR = 0;
      if (piece) {
        const dims = getPieceDimensions(piece);
        offsetC = (dims.width - 1) / 2;
        offsetR = (dims.height - 1) / 2;
      }

      const c = Math.round(localX / cellW - 0.5 - offsetC);
      const r = Math.round(localY / cellH - 0.5 - offsetR);
      if (r < 0 || r >= BOARD_SIZE || c < 0 || c >= BOARD_SIZE) return null;
      return { r, c };
    },
    []
  );

  const cellScreenCenter = useCallback((r: number, c: number) => {
    const el = boardRef.current;
    if (!el) return { x: window.innerWidth / 2, y: window.innerHeight / 2 };
    const rect = el.getBoundingClientRect();
    const pad = 8;
    const cellW = (rect.width - pad * 2) / BOARD_SIZE;
    const cellH = (rect.height - pad * 2) / BOARD_SIZE;
    return {
      x: rect.left + pad + (c + 0.5) * cellW,
      y: rect.top + pad + (r + 0.5) * cellH,
    };
  }, []);

  // Simulate a clean rewarded-ad experience (never silently fails)
  const runRewardedAd = useCallback(
    (label: string, onReward: () => void) => {
      setAdOverlay(label);
      schedule(() => {
        setAdOverlay(null);
        soundEngine.coin();
        onReward();
      }, 950);
    },
    [schedule]
  );

  // Check if game is lost
  const checkGameOver = useCallback(
    (nextBoard: BoardGrid, nextTray: (Piece | null)[], nextMoves: number, nextScore: number) => {
      if (mode === 'adventure' && nextMoves <= 0) {
        soundEngine.lose();
        setModal('lose');
        return true;
      }

      if (anyTrayPieceFits(nextBoard, nextTray)) return false;

      const empties = emptyCellCount(nextBoard);
      if (empties > GAME_OVER_EMPTY_LIMIT) {
        // Fair rescue: swap unplayable tray for fresh fitting pieces automatically!
        const rescued = dealPlayableTray(nextBoard, currentLevel, levelRngRef.current, false);
        setTray(rescued);
        showToast(save.lang === 'bn' ? 'নতুন ফিট পিস দেওয়া হলো!' : 'Fresh playable pieces dealt!');
        return false;
      }

      soundEngine.lose();
      updateSave((prev) => ({ ...prev, best: Math.max(prev.best, nextScore) }));
      setModal('lose');
      return true;
    },
    [mode, currentLevel, save.lang, showToast, updateSave]
  );

  // Execute a piece placement
  const placePiece = useCallback(
    (trayIdx: number, row: number, col: number) => {
      const piece = tray[trayIdx];
      if (!piece || clearingCells.size > 0) return false;
      if (!canPlaceOnBoard(board, piece, row, col)) {
        triggerShake();
        return false;
      }

      // Save undo snapshot
      setHistory((prev) => [
        ...prev.slice(-9),
        {
          board: cloneBoard(board),
          tray: [...tray],
          score,
          linesCleared,
          movesLeft,
          combo,
        },
      ]);

      const nextBoard = cloneBoard(board);
      const landed = new Set<string>();
      for (const cell of piece.cells) {
        const rr = row + cell.y;
        const cc = col + cell.x;
        nextBoard[rr][cc] = { color: piece.color, ice: 0 };
        landed.add(`${rr},${cc}`);
      }
      setLandingCells(landed);
      schedule(() => setLandingCells(new Set()), 220);

      // Tutorial completes on first valid move!
      if (!save.tutorialDone && mode === 'adventure' && currentLevel === 1) {
        updateSave({ tutorialDone: true });
      }

      setHint(null);
      setSelectedTrayIdx(null);
      soundEngine.place();

      // Detect completed rows & columns
      const { rows, cols } = getFullLinesAfterPlacement(board, piece, row, col);
      const clearedCount = rows.length + cols.length;
      const placedPoints = piece.cells.length * 5;
      const nextMoves = mode === 'adventure' ? Math.max(0, movesLeft - 1) : movesLeft;

      let nextTray = [...tray];
      nextTray[trayIdx] = null;
      const allUsed = nextTray.every((p) => p === null);

      const finishTurn = (finalBoard: BoardGrid, finalScore: number, finalLines: number, finalCombo: number) => {
        if (allUsed) {
          nextTray = dealPlayableTray(finalBoard, currentLevel, levelRngRef.current, false);
        }
        setBoard(finalBoard);
        setTray(nextTray);
        setScore(finalScore);
        setLinesCleared(finalLines);
        setMovesLeft(nextMoves);
        setCombo(finalCombo);

        const nextBest = Math.max(save.best, finalScore);
        if (nextBest > save.best) {
          updateSave({ best: nextBest });
        }

        // Check Adventure Victory!
        const iceRemaining = countIceOnBoard(finalBoard);
        if (mode === 'adventure' && finalLines >= targetLines && iceRemaining === 0) {
          const stars = nextMoves >= Math.floor(adventureMovesLimit(currentLevel) * 0.45) ? 3 : nextMoves >= 6 ? 2 : 1;
          const bonusCoins = 30 + stars * 15;
          setWinStars(stars);
          setWinCoins(bonusCoins);

          const today = dayKey();
          const newStreak = nextDailyStreak(save.dailyLastWin, save.dailyStreak);
          const nextUnlockedLevel = Math.max(save.adventureLevel, currentLevel + 1);

          updateSave((prev) => ({
            ...prev,
            best: Math.max(prev.best, finalScore + 50),
            points: prev.points + bonusCoins,
            adventureLevel: nextUnlockedLevel,
            dailyStreak: newStreak,
            dailyLastWin: today,
            levelStars: {
              ...prev.levelStars,
              [currentLevel]: Math.max(prev.levelStars[currentLevel] ?? 0, stars),
            },
            totalLinesCleared: prev.totalLinesCleared + clearedCount,
          }));

          evaluateAchievements({
            levelReached: nextUnlockedLevel,
            scoreRun: finalScore + 50,
            comboHit: finalCombo,
            streak: newStreak,
          });

          soundEngine.win();
          effectsRef.current?.confetti();
          schedule(() => soundEngine.star(0), 220);
          if (stars >= 2) schedule(() => soundEngine.star(1), 440);
          if (stars >= 3) schedule(() => soundEngine.star(2), 660);
          setModal('win');
          return;
        }

        evaluateAchievements({
          levelReached: save.adventureLevel,
          scoreRun: finalScore,
          comboHit: finalCombo,
          streak: save.dailyStreak,
        });

        checkGameOver(finalBoard, nextTray, nextMoves, finalScore);
      };

      if (clearedCount === 0) {
        finishTurn(nextBoard, score + placedPoints, linesCleared, 0);
        return true;
      }

      // Line clear burst!
      const newCombo = combo + 1;
      const lineBonus = clearedCount * 100 * newCombo + (clearedCount > 1 ? 60 * clearedCount : 0);
      const nextScore = score + placedPoints + lineBonus;
      const nextLines = linesCleared + clearedCount;

      const toClear = new Set<string>();
      for (const r of rows) {
        for (let c = 0; c < BOARD_SIZE; c++) toClear.add(`${r},${c}`);
      }
      for (const c of cols) {
        for (let r = 0; r < BOARD_SIZE; r++) toClear.add(`${r},${c}`);
      }

      setBoard(nextBoard);
      setTray(nextTray);
      setClearingCells(toClear);
      soundEngine.match(newCombo);

      // Particle bursts for every cleared cell
      let avgX = 0;
      let avgY = 0;
      let cnt = 0;
      toClear.forEach((key) => {
        const [r, c] = key.split(',').map(Number);
        const pos = cellScreenCenter(r, c);
        avgX += pos.x;
        avgY += pos.y;
        cnt++;
        const cell = nextBoard[r][c];
        if (cell) {
          effectsRef.current?.burstAt(pos.x, pos.y, cell.color, save.reducedFx ? 5 : 9);
        }
      });
      if (cnt > 0) {
        const label =
          newCombo >= 2
            ? `${newCombo}× COMBO! +${lineBonus}`
            : clearedCount >= 2
            ? `${clearedCount} LINES! +${lineBonus}`
            : `+${lineBonus}`;
        spawnFloatText(label, avgX / cnt, avgY / cnt, newCombo >= 2 ? '#FFDC3C' : '#8AD2FF');
      }

      schedule(() => {
        const clearedBoard = cloneBoard(nextBoard);
        toClear.forEach((key) => {
          const [r, c] = key.split(',').map(Number);
          const cell = clearedBoard[r][c];
          if (!cell) return;
          if (cell.ice && cell.ice > 0) {
            // Crack frosted ice layer on first clear!
            clearedBoard[r][c] = { color: cell.color, ice: 0 };
          } else {
            clearedBoard[r][c] = null;
          }
        });
        setClearingCells(new Set());
        updateSave((prev) => ({
          ...prev,
          totalLinesCleared: prev.totalLinesCleared + clearedCount,
        }));
        finishTurn(clearedBoard, nextScore, nextLines, newCombo);
      }, 310);

      return true;
    },
    [
      tray,
      board,
      clearingCells.size,
      score,
      linesCleared,
      movesLeft,
      combo,
      mode,
      currentLevel,
      targetLines,
      save,
      cellScreenCenter,
      checkGameOver,
      evaluateAchievements,
      schedule,
      spawnFloatText,
      triggerShake,
      updateSave,
    ]
  );

  // Bomb blast at (row, col)
  const triggerBombAt = useCallback(
    (row: number, col: number) => {
      const cells = bombCells(row, col);
      const nextBoard = cloneBoard(board);
      const clearedSet = new Set<string>();
      for (const { r, c } of cells) {
        if (nextBoard[r][c]) {
          clearedSet.add(`${r},${c}`);
        }
      }

      const center = cellScreenCenter(row, col);
      effectsRef.current?.bombWave(center.x, center.y);
      soundEngine.bomb();
      setBombMode(false);
      setBombHover(null);
      setClearingCells(clearedSet);
      spawnFloatText('BOOM!', center.x, center.y, '#FF8A8A');

      schedule(() => {
        for (const { r, c } of cells) {
          nextBoard[r][c] = null;
        }
        setClearingCells(new Set());
        setBoard(nextBoard);
        setScore((s) => s + clearedSet.size * 15);
      }, 300);
    },
    [board, cellScreenCenter, schedule, spawnFloatText]
  );

  // Power-ups
  const handleBombPower = () => {
    if (bombMode) {
      setBombMode(false);
      return;
    }
    const activate = () => {
      soundEngine.click();
      setBombMode(true);
      setSelectedTrayIdx(null);
      showToast(copy.bombPrompt);
    };
    if (save.inventory.bomb > 0) {
      updateSave((prev) => ({
        ...prev,
        inventory: { ...prev.inventory, bomb: Math.max(0, prev.inventory.bomb - 1) },
      }));
      activate();
    } else {
      runRewardedAd('Bomb', activate);
    }
  };

  const handleShufflePower = () => {
    const apply = () => {
      const nextTray = dealPlayableTray(board, currentLevel, Math.random, false);
      setTray(nextTray);
      setHint(null);
      setSelectedTrayIdx(null);
      soundEngine.match(1);
      showToast(save.lang === 'bn' ? 'নতুন ৩টি ব্লক এসেছে!' : 'Tray shuffled!');
    };
    if (save.inventory.shuffle > 0) {
      updateSave((prev) => ({
        ...prev,
        inventory: { ...prev.inventory, shuffle: Math.max(0, prev.inventory.shuffle - 1) },
      }));
      apply();
    } else {
      runRewardedAd('Shuffle', apply);
    }
  };

  const handleUndoPower = () => {
    if (history.length === 0) {
      triggerShake();
      showToast(save.lang === 'bn' ? 'ফিরিয়ে নেওয়ার মতো চাল নেই' : 'Nothing to undo yet');
      return;
    }
    const apply = () => {
      const last = history[history.length - 1];
      setHistory((prev) => prev.slice(0, -1));
      setBoard(last.board);
      setTray(last.tray);
      setScore(last.score);
      setLinesCleared(last.linesCleared);
      setMovesLeft(last.movesLeft);
      setCombo(last.combo);
      setHint(null);
      setSelectedTrayIdx(null);
      soundEngine.pickup();
    };
    if (save.inventory.undo > 0) {
      updateSave((prev) => ({
        ...prev,
        inventory: { ...prev.inventory, undo: Math.max(0, prev.inventory.undo - 1) },
      }));
      apply();
    } else {
      runRewardedAd('Undo', apply);
    }
  };

  const handleHintPower = () => {
    const found = findBestHint(board, tray);
    if (!found) {
      triggerShake();
      return;
    }
    const apply = () => {
      setHint(found);
      setSelectedTrayIdx(found.trayIndex);
      soundEngine.coin();
    };
    if (save.inventory.hint > 0) {
      updateSave((prev) => ({
        ...prev,
        inventory: { ...prev.inventory, hint: Math.max(0, prev.inventory.hint - 1) },
      }));
      apply();
    } else {
      runRewardedAd('Hint', apply);
    }
  };

  // Drag & Drop pointer tracking on window while dragging
  useEffect(() => {
    if (!dragState) return;
    const piece = tray[dragState.trayIdx];
    const onMove = (e: PointerEvent) => {
      const hover = getBoardCellAt(e.clientX, e.clientY - 46, piece);
      setDragState((prev) =>
        prev ? { ...prev, x: e.clientX, y: e.clientY - 46, hoverRow: hover?.r ?? null, hoverCol: hover?.c ?? null } : null
      );
    };
    const onUp = (e: PointerEvent) => {
      const hover = getBoardCellAt(e.clientX, e.clientY - 46, piece);
      const idx = dragState.trayIdx;
      setDragState(null);
      if (hover) {
        placePiece(idx, hover.r, hover.c);
      }
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
    window.addEventListener('pointercancel', onUp);
    return () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
      window.removeEventListener('pointercancel', onUp);
    };
  }, [dragState, tray, getBoardCellAt, placePiece]);

  // Ghost preview cells while dragging or hovering/hinting
  const ghostCells = useMemo(() => {
    const map = new Map<string, { valid: boolean; color: number }>();
    const clearSet = new Set<string>();

    if (dragState && dragState.hoverRow !== null && dragState.hoverCol !== null) {
      const p = tray[dragState.trayIdx];
      if (p) {
        const valid = canPlaceOnBoard(board, p, dragState.hoverRow, dragState.hoverCol);
        for (const c of p.cells) {
          map.set(`${dragState.hoverRow + c.y},${dragState.hoverCol + c.x}`, { valid, color: p.color });
        }
        if (valid) {
          const preview = getFullLinesAfterPlacement(board, p, dragState.hoverRow, dragState.hoverCol);
          for (const rr of preview.rows) for (let cc = 0; cc < BOARD_SIZE; cc++) clearSet.add(`${rr},${cc}`);
          for (const cc of preview.cols) for (let rr = 0; rr < BOARD_SIZE; rr++) clearSet.add(`${rr},${cc}`);
        }
      }
    } else if (hint && tray[hint.trayIndex]) {
      const p = tray[hint.trayIndex]!;
      for (const c of p.cells) {
        map.set(`${hint.row + c.y},${hint.col + c.x}`, { valid: true, color: p.color });
      }
    }
    return { map, clearSet };
  }, [dragState, hint, tray, board]);

  const bombPreviewSet = useMemo(() => {
    const s = new Set<string>();
    if (!bombMode || !bombHover) return s;
    for (const p of bombCells(bombHover.r, bombHover.c)) s.add(`${p.r},${p.c}`);
    return s;
  }, [bombMode, bombHover]);

  const dailyReady = save.dailyRewardClaimed !== dayKey();
  const unclaimedMedals = save.achievements.filter((id) => !save.claimedAchievements.includes(id)).length;
  const world = getWorldForLevel(mode === 'adventure' ? currentLevel : Math.max(1, Math.floor(score / 300) + 1));
  const iceLeft = useMemo(() => countIceOnBoard(board), [board]);
  const showTutorial = screen === 'game' && mode === 'adventure' && currentLevel === 1 && !save.tutorialDone && tray[0] !== null;

  const progressPct =
    mode === 'adventure'
      ? Math.min(100, Math.round((linesCleared / Math.max(1, targetLines)) * 100))
      : Math.round(tenLevelProgress(Math.floor(score / 250) + 1, (score % 250) / 250) * 100);

  return (
    <div
      className={`relative min-h-[100dvh] w-full overflow-hidden text-white select-none ${
        save.reducedFx ? 'reduced-fx' : ''
      }`}
      onPointerDown={() => soundEngine.unlock()}
    >
      {/* Background cosmic image + world tint + CSS fallback */}
      <div className="fixed inset-0 -z-20 bg-gradient-to-b from-[#25185A] via-[#19123B] to-[#0E0926]">
        {!bgFailed && (
          <img
            src={DESIGN_TOKENS.assets.bgCosmic}
            alt=""
            referrerPolicy="no-referrer"
            onError={() => setBgFailed(true)}
            className="w-full h-full object-cover opacity-85"
          />
        )}
        <div className={`absolute inset-0 bg-gradient-to-b ${world.tint} transition-colors duration-700`} />
      </div>

      {/* Slow drifting ambient crystal facets */}
      {!save.reducedFx && (
        <div className="fixed inset-0 -z-10 overflow-hidden pointer-events-none" aria-hidden="true">
          <div className="absolute top-[12%] -left-6 w-20 h-20 rounded-2xl bg-[#32AAFF]/14 rotate-12 animate-drift-slow border border-white/10" />
          <div className="absolute top-[28%] -right-8 w-24 h-24 rounded-3xl bg-[#FF5CA8]/14 -rotate-12 animate-drift-reverse border border-white/10" />
          <div className="absolute bottom-[22%] left-[8%] w-16 h-16 rounded-2xl bg-[#FFDC3C]/12 rotate-45 animate-drift-reverse border border-white/10" />
          <div className="absolute bottom-[10%] right-[12%] w-14 h-14 rounded-2xl bg-[#46D26E]/12 rotate-12 animate-drift-slow border border-white/10" />
        </div>
      )}

      {/* Particle & Confetti Layer */}
      <EffectsLayer ref={effectsRef} reducedFx={save.reducedFx} />

      {/* Floating Combo / Score Popups */}
      <div className="fixed inset-0 pointer-events-none z-40">
        {floatTexts.map((ft) => (
          <div
            key={ft.id}
            style={{
              left: ft.x,
              top: ft.y,
              color: ft.color,
              textShadow: '0 3px 0 rgba(0,0,0,0.5), 0 0 18px rgba(255,220,60,0.55)',
            }}
            className="absolute font-display text-xl sm:text-2xl font-bold whitespace-nowrap animate-float-up"
          >
            {ft.text}
          </div>
        ))}
      </div>

      {/* Toast Notification */}
      {toast && (
        <div className="fixed top-20 left-1/2 -translate-x-1/2 z-50 px-5 py-2.5 rounded-2xl bg-[#120C30]/95 border border-white/25 text-sm font-semibold text-white shadow-xl animate-screen-in whitespace-nowrap">
          {toast}
        </div>
      )}

      {/* Rewarded Ad Simulation Loading Overlay */}
      {adOverlay && (
        <div className="fixed inset-0 z-50 bg-[#0B0721]/82 backdrop-blur-sm flex flex-col items-center justify-center gap-4">
          <div className="w-12 h-12 rounded-full border-4 border-white/20 border-t-[#FFDC3C] animate-spin" />
          <div className="font-display text-lg font-bold text-white">
            Loading {adOverlay} Reward...
          </div>
        </div>
      )}

      {/* ============ 1. SPLASH SCREEN ============ */}
      {screen === 'splash' && (
        <div
          onClick={() => setScreen('home')}
          className="fixed inset-0 flex flex-col items-center justify-center gap-7 px-6 cursor-pointer"
        >
          <div className="animate-logo-bounce flex flex-col items-center gap-5">
            <div className="w-24 h-24 rounded-[28px] overflow-hidden shadow-[0_14px_34px_rgba(0,0,0,0.55)] border-2 border-white/30">
              {!iconFailed ? (
                <img
                  src={DESIGN_TOKENS.assets.appIcon}
                  alt="Prism Pop"
                  referrerPolicy="no-referrer"
                  onError={() => setIconFailed(true)}
                  className="w-full h-full object-cover"
                />
              ) : (
                <div className="w-full h-full bg-gradient-to-br from-[#32AAFF] via-[#AA64FF] to-[#FF5CA8]" />
              )}
            </div>
            <PrismLogo />
          </div>

          <div className="w-full max-w-[240px] flex flex-col items-center gap-2.5">
            <div className="w-full h-3.5 rounded-full bg-white/15 p-0.5 overflow-hidden border border-white/15">
              <div
                className="h-full rounded-full transition-all duration-150"
                style={{
                  width: `${splashProgress}%`,
                  background: 'linear-gradient(90deg, #32AAFF 0%, #FF5CA8 52%, #FFDC3C 100%)',
                }}
              />
            </div>
            <span className="text-xs font-semibold text-[#C8C1EA]">{copy.loading}</span>
          </div>
        </div>
      )}

      {/* ============ 2. HOME SCREEN ============ */}
      {screen === 'home' && (
        <div className="min-h-[100dvh] flex flex-col justify-between max-w-lg mx-auto px-4 safe-top safe-bottom animate-screen-in">
          {/* Top Bar: Coins + Settings */}
          <div className="flex items-center justify-between pt-1 pb-2">
            <button
              onClick={() => {
                soundEngine.click();
                setModal('shop');
              }}
              className="btn-3d h-11 px-4 rounded-2xl bg-[#231954]/90 border border-[#FFDC3C]/40 flex items-center gap-2 font-display font-bold text-[#FFDC3C] tabular-nums cursor-pointer"
              style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
            >
              <span className="w-5 h-5 rounded-full bg-gradient-to-b from-[#FFF199] to-[#D68B00] inline-flex items-center justify-center text-[11px] text-[#4A2800] font-black">
                ★
              </span>
              <span>{save.points}</span>
            </button>

            <div className="flex items-center gap-2">
              <button
                onClick={handleDownloadAndroidZip}
                disabled={downloadingZip}
                className="btn-3d w-11 h-11 rounded-2xl bg-[#46D26E]/25 border border-[#46D26E]/60 flex items-center justify-center text-[#9CF584] cursor-pointer disabled:opacity-55"
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
                aria-label={copy.downloadZip}
                title={copy.downloadZip}
              >
                <Download className={`w-5 h-5 ${downloadingZip ? 'animate-bounce' : ''}`} />
              </button>
              <button
                onClick={() => {
                  const next = !save.music;
                  soundEngine.setMusicOn(next);
                  soundEngine.click();
                  updateSave({ music: next });
                }}
                className={`btn-3d w-11 h-11 rounded-2xl border flex items-center justify-center cursor-pointer ${
                  save.music
                    ? 'bg-[#32AAFF]/25 border-[#32AAFF]/60 text-[#8AD2FF]'
                    : 'bg-[#231954]/90 border-white/15 text-white/50'
                }`}
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
                aria-label={copy.music}
                title={copy.music}
              >
                {save.music ? <Music className="w-5 h-5" /> : <VolumeX className="w-5 h-5" />}
              </button>
              <button
                onClick={() => {
                  soundEngine.click();
                  updateSave({ lang: save.lang === 'en' ? 'bn' : 'en' });
                }}
                className="btn-3d h-11 px-3 rounded-2xl bg-[#231954]/90 border border-white/15 text-xs font-bold text-white cursor-pointer"
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
              >
                {save.lang === 'en' ? 'বাংলা' : 'EN'}
              </button>
              <button
                onClick={() => {
                  soundEngine.click();
                  setModal('settings');
                }}
                className="btn-3d w-11 h-11 rounded-2xl bg-[#231954]/90 border border-white/15 flex items-center justify-center text-white cursor-pointer"
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
                aria-label={copy.settings}
              >
                <Settings className="w-5 h-5" />
              </button>
            </div>
          </div>

          {/* Center Hero: 3D Logo + Play CTAs */}
          <div className="flex-1 flex flex-col items-center justify-center gap-6 py-4">
            <PrismLogo />

            {/* Subtle unboxed summary strip */}
            <div className="flex items-center gap-3 text-xs font-semibold text-[#D6D0F5] tabular-nums">
              <span>{copy.level} {save.adventureLevel}</span>
              <span aria-hidden="true" className="text-white/35">·</span>
              <span>{copy.best} {save.best}</span>
              <span aria-hidden="true" className="text-white/35">·</span>
              <span>{copy.streak} {save.dailyStreak}</span>
            </div>

            <div className="w-full max-w-[290px] flex flex-col gap-3.5 mt-1">
              <button
                onClick={() => {
                  soundEngine.click();
                  setScreen('map');
                }}
                className="btn-3d animate-gentle-pulse gloss-sweep relative overflow-hidden h-15 rounded-[22px] flex items-center justify-center gap-2.5 font-display text-xl font-bold text-white cursor-pointer"
                style={{
                  background: 'linear-gradient(180deg, #FF8FC5 0%, #FF5CA8 48%, #C2226E 100%)',
                  boxShadow: DESIGN_TOKENS.shadows.btnAccent,
                }}
              >
                <MapIcon className="w-6 h-6" />
                <span>{copy.playAdventure}</span>
              </button>

              <button
                onClick={() => startGame('classic', 1)}
                className="btn-3d h-13 rounded-[20px] flex items-center justify-center gap-2 font-display text-base font-bold text-white cursor-pointer"
                style={{
                  background: 'linear-gradient(180deg, #74C8FF 0%, #32AAFF 48%, #1666C4 100%)',
                  boxShadow: DESIGN_TOKENS.shadows.btnPrimary,
                }}
              >
                <Play className="w-5 h-5 fill-current" />
                <span>{copy.playClassic}</span>
              </button>
            </div>
          </div>

          {/* Bottom Dock + More Games Preview Strip */}
          <div className="flex flex-col gap-3 pb-1">
            <div className="grid grid-cols-4 gap-2.5">
              <button
                onClick={() => {
                  soundEngine.click();
                  setModal('daily');
                }}
                className="btn-3d relative min-h-[64px] rounded-2xl bg-[#261A5C]/90 border border-white/15 flex flex-col items-center justify-center gap-1 cursor-pointer"
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
              >
                {dailyReady && (
                  <span className="w-2.5 h-2.5 rounded-full bg-[#FF5C5C] ring-2 ring-[#19123B] absolute top-1.5 right-1.5" />
                )}
                <Gift className="w-5 h-5 text-[#FFDC3C]" />
                <span className="text-[11px] font-bold text-white">{copy.daily}</span>
              </button>

              <button
                onClick={() => {
                  soundEngine.click();
                  setModal('shop');
                }}
                className="btn-3d min-h-[64px] rounded-2xl bg-[#261A5C]/90 border border-white/15 flex flex-col items-center justify-center gap-1 cursor-pointer"
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
              >
                <ShoppingBag className="w-5 h-5 text-[#FF5CA8]" />
                <span className="text-[11px] font-bold text-white">{copy.shop}</span>
              </button>

              <button
                onClick={() => {
                  soundEngine.click();
                  setModal('medals');
                }}
                className="btn-3d relative min-h-[64px] rounded-2xl bg-[#261A5C]/90 border border-white/15 flex flex-col items-center justify-center gap-1 cursor-pointer"
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
              >
                {unclaimedMedals > 0 && (
                  <span className="w-2.5 h-2.5 rounded-full bg-[#46D26E] ring-2 ring-[#19123B] absolute top-1.5 right-1.5" />
                )}
                <Award className="w-5 h-5 text-[#46D26E]" />
                <span className="text-[11px] font-bold text-white">{copy.medals}</span>
              </button>

              <button
                onClick={() => {
                  soundEngine.click();
                  setScreen('spin');
                }}
                className="btn-3d min-h-[64px] rounded-2xl bg-[#261A5C]/90 border border-white/15 flex flex-col items-center justify-center gap-1 cursor-pointer"
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
              >
                <Sparkles className="w-5 h-5 text-[#32AAFF]" />
                <span className="text-[11px] font-bold text-white">{copy.spin}</span>
              </button>
            </div>

            {/* Compact More Games Strip */}
            <button
              onClick={() => {
                soundEngine.click();
                setScreen('moreGames');
              }}
              className="btn-3d w-full rounded-2xl bg-[#160F38]/85 border border-white/12 px-3 py-2 flex items-center justify-between gap-2 cursor-pointer"
            >
              <div className="flex items-center gap-2 overflow-hidden">
                {MORE_GAMES.slice(0, 4).map((g) => (
                  <div
                    key={g.packageId}
                    className="w-9 h-9 rounded-xl flex items-center justify-center text-lg shrink-0 border border-white/20"
                    style={{ background: `linear-gradient(150deg, ${g.c1}, ${g.c2})` }}
                  >
                    {g.emoji}
                  </div>
                ))}
                <span className="text-xs font-display font-bold text-white ml-1 whitespace-nowrap">
                  {copy.moreGames}
                </span>
              </div>
              <ChevronRight className="w-4 h-4 text-white/60 shrink-0" />
            </button>
          </div>
        </div>
      )}

      {/* ============ 3. LEVEL MAP SCREEN ============ */}
      {screen === 'map' && (
        <LevelMap
          highestLevel={save.adventureLevel}
          levelStars={save.levelStars}
          coins={save.points}
          copy={copy}
          onSelectLevel={(lvl) => startGame('adventure', lvl)}
          onBack={() => {
            soundEngine.click();
            setScreen('home');
          }}
        />
      )}

      {/* ============ 4. SPIN WHEEL SCREEN ============ */}
      {screen === 'spin' && (
        <SpinWheel
          coins={save.points}
          copy={copy}
          onWinCoins={(amount) => {
            effectsRef.current?.confetti();
            updateSave((prev) => ({ ...prev, points: prev.points + amount }));
          }}
          onBack={() => setScreen('home')}
        />
      )}

      {/* ============ 5. MORE GAMES SCREEN ============ */}
      {screen === 'moreGames' && (
        <MoreGamesView
          copy={copy}
          onBack={() => setScreen('home')}
          onSelectToast={(msg) => showToast(msg)}
        />
      )}

      {/* ============ 6. ACTIVE GAME SCREEN ============ */}
      {screen === 'game' && (
        <div className="min-h-[100dvh] flex flex-col justify-between max-w-[460px] mx-auto px-3 safe-top safe-bottom animate-screen-in">
          {/* Game Top HUD */}
          <div className="pt-1 pb-2 flex flex-col gap-2">
            <div className="flex items-center justify-between gap-2">
              <button
                onClick={() => {
                  soundEngine.click();
                  setModal('pause');
                }}
                className="btn-3d w-11 h-11 rounded-2xl bg-[#261A5C]/90 border border-white/15 flex items-center justify-center text-white shrink-0 cursor-pointer"
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
                aria-label={copy.pause}
              >
                <Pause className="w-5 h-5" />
              </button>

              <div className="flex-1 grid grid-cols-3 gap-2">
                <div className="rounded-2xl bg-[#1A1242]/88 border border-white/12 py-1.5 px-2 text-center">
                  <div className="text-[10px] font-semibold text-[#C8C1EA] leading-tight">
                    {mode === 'adventure' ? copy.level : copy.best}
                  </div>
                  <div className="font-display text-base sm:text-lg font-bold text-[#32AAFF] leading-tight tabular-nums">
                    {mode === 'adventure' ? currentLevel : save.best}
                  </div>
                </div>

                <div className="rounded-2xl bg-[#1A1242]/88 border border-white/12 py-1.5 px-2 text-center">
                  <div className="text-[10px] font-semibold text-[#C8C1EA] leading-tight">
                    {copy.score}
                  </div>
                  <div className="font-display text-base sm:text-lg font-bold text-[#FFDC3C] leading-tight tabular-nums">
                    {score}
                  </div>
                </div>

                <div className="rounded-2xl bg-[#1A1242]/88 border border-white/12 py-1.5 px-2 text-center">
                  <div className="text-[10px] font-semibold text-[#C8C1EA] leading-tight">
                    {mode === 'adventure' ? copy.moves : copy.lines}
                  </div>
                  <div
                    className={`font-display text-base sm:text-lg font-bold leading-tight tabular-nums ${
                      mode === 'adventure' && movesLeft <= 5 ? 'text-[#FF5C5C]' : 'text-[#46D26E]'
                    }`}
                  >
                    {mode === 'adventure' ? movesLeft : linesCleared}
                  </div>
                </div>
              </div>

              <button
                onClick={() => {
                  const next = !save.music;
                  soundEngine.setMusicOn(next);
                  soundEngine.click();
                  updateSave({ music: next });
                }}
                className={`btn-3d w-11 h-11 rounded-2xl border flex items-center justify-center shrink-0 cursor-pointer ${
                  save.music
                    ? 'bg-[#32AAFF]/25 border-[#32AAFF]/60 text-[#8AD2FF]'
                    : 'bg-[#261A5C]/90 border-white/15 text-white/50'
                }`}
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
                aria-label={copy.music}
                title={copy.music}
              >
                {save.music ? <Music className="w-5 h-5" /> : <VolumeX className="w-5 h-5" />}
              </button>
            </div>

            {/* Progress Bar + Goal readout */}
            <div className="flex items-center gap-2.5 px-1">
              <div className="flex-1 h-3 rounded-full bg-[#110B2B]/90 border border-white/12 overflow-hidden p-0.5">
                <div
                  className="h-full rounded-full transition-all duration-300"
                  style={{
                    width: `${progressPct}%`,
                    background:
                      mode === 'adventure'
                        ? 'linear-gradient(90deg, #46D26E 0%, #9CF584 100%)'
                        : 'linear-gradient(90deg, #32AAFF 0%, #FFDC3C 100%)',
                  }}
                />
              </div>

              {mode === 'adventure' && (
                <div className="flex items-center gap-2 text-xs font-bold text-white tabular-nums shrink-0">
                  <span className="text-[#9CF584]">
                    {linesCleared}/{targetLines} {copy.lines}
                  </span>
                  {iceLeft > 0 && (
                    <span className="flex items-center gap-0.5 text-[#AEEFFF]">
                      <Snowflake className="w-3.5 h-3.5" />
                      {iceLeft}
                    </span>
                  )}
                  {isReliefLevel(currentLevel) && (
                    <span className="text-[#2AD4C4] text-[10px]">{copy.reliefTag}</span>
                  )}
                </div>
              )}
            </div>

            {/* Bomb Aiming Active Banner */}
            {bombMode && (
              <div className="rounded-2xl bg-[#FF5C5C]/25 border border-[#FF5C5C]/70 px-3.5 py-2 flex items-center justify-between gap-2 animate-screen-in">
                <span className="text-xs font-bold text-white">{copy.bombPrompt}</span>
                <button
                  onClick={() => setBombMode(false)}
                  className="px-2.5 py-1 rounded-lg bg-white/15 text-xs font-bold text-white flex items-center gap-1 cursor-pointer shrink-0"
                >
                  <X className="w-3.5 h-3.5" />
                  {copy.cancel}
                </button>
              </div>
            )}

            {/* First-time Tutorial Prompt */}
            {showTutorial && !bombMode && (
              <div className="rounded-2xl bg-[#32AAFF]/20 border border-[#32AAFF]/55 px-3.5 py-2 text-xs font-semibold text-white text-center animate-screen-in">
                {copy.tutorialHint}
              </div>
            )}
          </div>

          {/* 8×8 Glossy 3D Crystal Board */}
          <div className="flex items-center justify-center my-auto py-1">
            <div
              ref={boardRef}
              className={`relative w-full max-w-[400px] aspect-square rounded-[22px] p-2 border border-white/18 ${
                shaking ? 'animate-shake' : ''
              }`}
              style={{
                background: 'linear-gradient(175deg, #160F38 0%, #0E0926 100%)',
                boxShadow:
                  '0 18px 42px rgba(4, 2, 18, 0.72), inset 0 2px 6px rgba(0, 0, 0, 0.55)',
              }}
            >
              <div className="grid grid-cols-8 grid-rows-8 gap-1 w-full h-full">
                {board.map((row, r) =>
                  row.map((cell, c) => {
                    const key = `${r},${c}`;
                    const ghost = ghostCells.map.get(key);
                    const willClear = ghostCells.clearSet.has(key);
                    const isBombTarget = bombPreviewSet.has(key);
                    const isClearing = clearingCells.has(key);
                    const isLanding = landingCells.has(key);

                    return (
                      <div
                        key={key}
                        onPointerEnter={() => {
                          if (bombMode) setBombHover({ r, c });
                        }}
                        onClick={() => {
                          if (bombMode) {
                            triggerBombAt(r, c);
                          } else if (selectedTrayIdx !== null) {
                            placePiece(selectedTrayIdx, r, c);
                          }
                        }}
                        className={[
                          'relative rounded-[7px] flex items-center justify-center transition-colors cursor-pointer',
                          !cell ? 'bg-white/[0.06]' : '',
                          willClear ? 'ring-2 ring-[#FFDC3C] brightness-125' : '',
                          isBombTarget ? 'ring-2 ring-[#FF5C5C] bg-[#FF5C5C]/35' : '',
                        ].join(' ')}
                      >
                        {cell && (
                          <GlossyTile
                            colorIndex={cell.color}
                            ice={cell.ice}
                            popping={isClearing}
                            landing={isLanding}
                            targetGlow={isBombTarget || willClear}
                          />
                        )}

                        {!cell && ghost && (
                          <div
                            className={`absolute inset-0 rounded-[7px] border-2 ${
                              ghost.valid
                                ? 'border-white/90 opacity-80'
                                : 'border-[#FF5C5C] bg-[#FF5C5C]/30 opacity-85'
                            }`}
                            style={
                              ghost.valid
                                ? {
                                    backgroundColor:
                                      BLOCK_PALETTE[ghost.color % BLOCK_PALETTE.length].fill,
                                  }
                                : undefined
                            }
                          />
                        )}
                      </div>
                    );
                  })
                )}
              </div>
            </div>
          </div>

          {/* Piece Tray (3 slots, drag OR tap to select!) */}
          <div className="relative pt-2 pb-1">
            <div className="grid grid-cols-3 gap-2.5 h-[96px] sm:h-[108px]">
              {tray.map((piece, idx) => {
                if (!piece) {
                  return (
                    <div
                      key={`empty-${idx}`}
                      className="rounded-2xl bg-[#150E36]/45 border border-white/8"
                    />
                  );
                }

                const dims = getPieceDimensions(piece);
                const cellPx = Math.min(20, Math.floor(66 / Math.max(dims.width, dims.height)));
                const isSelected = selectedTrayIdx === idx;
                const isHinted = hint?.trayIndex === idx || (showTutorial && idx === 0);
                const isDragging = dragState?.trayIdx === idx;

                return (
                  <button
                    key={piece.id}
                    type="button"
                    onPointerDown={(e) => {
                      e.preventDefault();
                      soundEngine.pickup();
                      setSelectedTrayIdx(idx);
                      const hover = getBoardCellAt(e.clientX, e.clientY - 46, piece);
                      setDragState({
                        trayIdx: idx,
                        x: e.clientX,
                        y: e.clientY - 46,
                        hoverRow: hover?.r ?? null,
                        hoverCol: hover?.c ?? null,
                      });
                    }}
                    className={[
                      'relative rounded-2xl flex items-center justify-center touch-none cursor-grab active:cursor-grabbing transition-all',
                      isSelected
                        ? 'bg-[#36277A]/90 ring-2 ring-[#FFDC3C] -translate-y-1.5 shadow-lg'
                        : isHinted
                        ? 'bg-[#2B2064]/90 ring-2 ring-[#32AAFF] animate-gentle-pulse'
                        : 'bg-[#1D1448]/78 border border-white/12',
                      isDragging ? 'opacity-25 scale-90' : '',
                    ].join(' ')}
                  >
                    <div
                      className="relative"
                      style={{
                        width: dims.width * (cellPx + 2),
                        height: dims.height * (cellPx + 2),
                      }}
                    >
                      {piece.cells.map((pt, ci) => (
                        <div
                          key={ci}
                          className="absolute"
                          style={{
                            left: pt.x * (cellPx + 2),
                            top: pt.y * (cellPx + 2),
                            width: cellPx,
                            height: cellPx,
                          }}
                        >
                          <GlossyTile colorIndex={piece.color} />
                        </div>
                      ))}
                    </div>

                    {/* First-time animated hand tutorial */}
                    {showTutorial && idx === 0 && !dragState && (
                      <div
                        className="absolute -bottom-2 right-4 pointer-events-none z-30 animate-tutorial-hand"
                        style={
                          {
                            '--dx': '95px',
                            '--dy': '-235px',
                          } as React.CSSProperties
                        }
                      >
                        <div className="w-10 h-10 rounded-full bg-white text-[#19123B] flex items-center justify-center shadow-[0_8px_18px_rgba(0,0,0,0.45)]">
                          <Hand className="w-6 h-6" />
                        </div>
                      </div>
                    )}
                  </button>
                );
              })}
            </div>
          </div>

          {/* Power-Up Dock */}
          <div className="grid grid-cols-5 gap-2 pt-2 pb-1.5">
            {[
              {
                label: copy.hint,
                count: save.inventory.hint,
                icon: <Lightbulb className="w-5 h-5 text-[#FFF199]" />,
                onClick: handleHintPower,
                active: !!hint,
              },
              {
                label: copy.undo,
                count: save.inventory.undo,
                icon: <Undo2 className="w-5 h-5 text-[#C4A6FF]" />,
                onClick: handleUndoPower,
                active: false,
              },
              {
                label: copy.bomb,
                count: save.inventory.bomb,
                icon: <Bomb className="w-5 h-5 text-[#FF8A8A]" />,
                onClick: handleBombPower,
                active: bombMode,
              },
              {
                label: copy.shuffle,
                count: save.inventory.shuffle,
                icon: <Shuffle className="w-5 h-5 text-[#74C8FF]" />,
                onClick: handleShufflePower,
                active: false,
              },
              {
                label: copy.restart,
                count: null,
                icon: <RotateCcw className="w-5 h-5 text-[#9CF584]" />,
                onClick: () => startGame(mode, currentLevel),
                active: false,
              },
            ].map((btn) => (
              <button
                key={btn.label}
                onClick={btn.onClick}
                className={`btn-3d relative min-h-[54px] rounded-2xl flex flex-col items-center justify-center gap-0.5 cursor-pointer border ${
                  btn.active
                    ? 'bg-[#FF5C5C]/30 border-[#FFDC3C]'
                    : 'bg-[#231954]/92 border-white/14'
                }`}
                style={{ boxShadow: DESIGN_TOKENS.shadows.btnNeutral }}
              >
                {btn.count !== null && (
                  <span className="absolute -top-1.5 -right-1 min-w-[19px] h-[19px] px-1 rounded-full bg-[#120C30] border border-white/25 text-[10px] font-bold text-[#FFDC3C] flex items-center justify-center tabular-nums">
                    {btn.count > 0 ? btn.count : 'Ad'}
                  </span>
                )}
                {btn.icon}
                <span className="text-[10px] font-bold text-white/95 leading-none">{btn.label}</span>
              </button>
            ))}
          </div>

          {/* Dedicated Banner Ad Safe Strip (never overlaps buttons or board!) */}
          <div className="h-[46px] rounded-xl bg-[#0F0A28]/70 border border-white/8 flex items-center justify-center text-[11px] font-medium text-white/35 mt-1 shrink-0">
            {copy.adBannerPlaceholder}
          </div>
        </div>
      )}

      {/* Floating Dragged Piece */}
      {dragState && tray[dragState.trayIdx] && (() => {
        const piece = tray[dragState.trayIdx]!;
        const dims = getPieceDimensions(piece);
        const cellPx = Math.min(40, Math.floor((boardRef.current?.clientWidth ?? 340) / 8.8));
        return (
          <div
            className="fixed pointer-events-none z-50 -translate-x-1/2 -translate-y-1/2 scale-105 opacity-95 drop-shadow-[0_14px_22px_rgba(0,0,0,0.6)]"
            style={{ left: dragState.x, top: dragState.y }}
          >
            <div
              className="relative"
              style={{
                width: dims.width * (cellPx + 3),
                height: dims.height * (cellPx + 3),
              }}
            >
              {piece.cells.map((pt, ci) => (
                <div
                  key={ci}
                  className="absolute"
                  style={{
                    left: pt.x * (cellPx + 3),
                    top: pt.y * (cellPx + 3),
                    width: cellPx,
                    height: cellPx,
                  }}
                >
                  <GlossyTile colorIndex={piece.color} />
                </div>
              ))}
            </div>
          </div>
        );
      })()}

      {/* ============ MODALS ============ */}
      {modal === 'pause' && (
        <PauseModal
          copy={copy}
          onResume={() => setModal(null)}
          onRestart={() => startGame(mode, currentLevel)}
          onHome={() => setModal('exit')}
        />
      )}

      {modal === 'exit' && (
        <ExitConfirmModal
          copy={copy}
          onStay={() => setModal(null)}
          onLeave={() => {
            clearTimers();
            setModal(null);
            setScreen('home');
          }}
        />
      )}

      {modal === 'settings' && (
        <SettingsModal
          save={save}
          copy={copy}
          downloadingZip={downloadingZip}
          onDownloadZip={handleDownloadAndroidZip}
          onUpdate={updateSave}
          onOpenPrivacy={() => setModal('privacy')}
          onClose={() => setModal(null)}
        />
      )}

      {modal === 'privacy' && (
        <PrivacyModal copy={copy} lang={save.lang} onClose={() => setModal('settings')} />
      )}

      {modal === 'daily' && (
        <DailyRewardModal
          copy={copy}
          streak={save.dailyStreak}
          ready={dailyReady}
          onClaim={(dayIdx) => {
            const reward = DAILY_REWARD_DAYS[dayIdx] ?? DAILY_REWARD_DAYS[0];
            soundEngine.coin();
            effectsRef.current?.confetti();
            updateSave((prev) => ({
              ...prev,
              points: prev.points + reward.coins,
              dailyRewardClaimed: dayKey(),
              inventory:
                dayIdx === 6
                  ? { ...prev.inventory, bomb: prev.inventory.bomb + 1 }
                  : prev.inventory,
            }));
            showToast(`+${reward.coins} Coins!`);
          }}
          onClose={() => setModal(null)}
        />
      )}

      {modal === 'shop' && (
        <ShopModal
          copy={copy}
          lang={save.lang}
          coins={save.points}
          inventory={save.inventory}
          onBuy={(itemId) => {
            const item = SHOP_ITEMS.find((i) => i.id === itemId);
            if (!item) return;
            if (save.points < item.price) {
              triggerShake();
              showToast(copy.notEnoughCoins);
              return;
            }
            soundEngine.coin();
            updateSave((prev) => {
              const inv = { ...prev.inventory };
              if (item.kind === 'bundle') {
                inv.bomb += 2;
                inv.shuffle += 2;
                inv.undo += 3;
                inv.hint += 3;
              } else {
                inv[item.kind] += item.amount;
              }
              return { ...prev, points: prev.points - item.price, inventory: inv };
            });
            showToast(`${save.lang === 'bn' ? item.titleBn : item.titleEn} added!`);
          }}
          onClose={() => setModal(null)}
        />
      )}

      {modal === 'medals' && (
        <MedalsModal
          copy={copy}
          lang={save.lang}
          save={save}
          onClaimAchievement={(id, reward) => {
            soundEngine.coin();
            effectsRef.current?.confetti();
            updateSave((prev) => ({
              ...prev,
              points: prev.points + reward,
              claimedAchievements: [...prev.claimedAchievements, id],
            }));
            showToast(`+${reward} Coins!`);
          }}
          onClose={() => setModal(null)}
        />
      )}

      {modal === 'win' && (
        <WinModal
          copy={copy}
          level={currentLevel}
          score={score}
          stars={winStars}
          rewardCoins={winCoins}
          onNext={() => startGame('adventure', currentLevel + 1)}
          onHome={() => {
            setModal(null);
            setScreen('map');
          }}
        />
      )}

      {modal === 'lose' && (
        <LoseModal
          copy={copy}
          score={score}
          best={save.best}
          secondChanceUsed={secondChanceUsed}
          onRetry={() => startGame(mode, currentLevel)}
          onExtraChance={() => {
            runRewardedAd('Second Chance', () => {
              setSecondChanceUsed(true);
              setModal(null);
              // Clear middle 3 rows and grant 6 extra moves in Adventure
              const rescued = cloneBoard(board);
              for (let r = 2; r <= 4; r++) {
                for (let c = 0; c < BOARD_SIZE; c++) rescued[r][c] = null;
              }
              setBoard(rescued);
              setMovesLeft((m) => m + 6);
              setTray(dealPlayableTray(rescued, currentLevel, Math.random, false));
              effectsRef.current?.confetti();
            });
          }}
          onHome={() => {
            setModal(null);
            setScreen('home');
          }}
        />
      )}

      {modal === 'offline' && <OfflineModal copy={copy} onClose={() => setModal(null)} />}
    </div>
  );
}
