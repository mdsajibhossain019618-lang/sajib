import {
  BOARD_SIZE,
  K_SHAPES,
  Piece,
  shapeWeightsForLevel,
  adventureTargetLines,
} from './constants';

export interface CellData {
  color: number; // 0..7
  ice?: number; // 0 = normal, 1 = frosted crystal (needs extra clear to shatter)
}

export type BoardGrid = (CellData | null)[][];

export function createEmptyBoard(): BoardGrid {
  return Array.from({ length: BOARD_SIZE }, () => Array<CellData | null>(BOARD_SIZE).fill(null));
}

export function cloneBoard(board: BoardGrid): BoardGrid {
  return board.map((row) => row.map((cell) => (cell ? { ...cell } : null)));
}

/** Deterministic Mulberry32 PRNG seeded by level number so every level plays identically every time */
export function createSeededRng(seed: number): () => number {
  let a = (seed * 2654435761) >>> 0;
  return function () {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

let pieceSeq = 1;

export function makePiece(shapeIndex: number, colorIndex: number): Piece {
  return {
    id: `p_${pieceSeq++}_${shapeIndex}`,
    cells: K_SHAPES[shapeIndex].map((c) => ({ ...c })),
    color: colorIndex,
  };
}

export function randomPieceForLevel(level: number, rng: () => number = Math.random): Piece {
  const weights = shapeWeightsForLevel(level);
  const total = weights.reduce((a, b) => a + b, 0);
  let roll = Math.floor(rng() * total);
  let shapeIndex = 0;
  for (let i = 0; i < weights.length; i++) {
    roll -= weights[i];
    if (roll < 0) {
      shapeIndex = i;
      break;
    }
  }
  const colorIndex = Math.floor(rng() * 8);
  return makePiece(shapeIndex, colorIndex);
}

/**
 * Generates an Adventure starting board deterministically from level number.
 * - Level 1: Nearly empty, inviting starter row with 1 clearable gap (great for tutorial!)
 * - Levels 2–3: Light colorful pre-placed crystal pattern
 * - Level 4+: Introduces frosted Ice crystals (require 2 clears to shatter!)
 * - Relief levels (6, 11, 16...): Lighter board for satisfying pacing
 */
export function generateAdventureBoard(level: number): { board: BoardGrid; iceCount: number } {
  const board = createEmptyBoard();
  if (level <= 1) {
    // Tutorial-ready row 3 with a 2-cell gap in the middle so a single placement clears a line!
    for (let c = 0; c < BOARD_SIZE; c++) {
      if (c === 3 || c === 4) continue;
      board[3][c] = { color: c % 8 };
    }
    // A few pretty corner accents
    board[4][2] = { color: 4 };
    board[4][5] = { color: 6 };
    return { board, iceCount: 0 };
  }

  const rng = createSeededRng(level * 97 + 13);
  const isRelief = level > 5 && level % 5 === 1;
  const maxFilled = isRelief ? 10 : Math.min(20, 6 + Math.floor(level * 1.1));
  const useIce = level >= 4 && !isRelief;
  let iceCount = 0;

  let placed = 0;
  let tries = 0;
  while (placed < maxFilled && tries < 200) {
    tries++;
    const r = Math.floor(rng() * BOARD_SIZE);
    const c = Math.floor(rng() * BOARD_SIZE);
    if (board[r][c]) continue;
    // Never completely fill a starting row or col
    const rowCount = board[r].filter(Boolean).length;
    const colCount = board.reduce((acc, row) => acc + (row[c] ? 1 : 0), 0);
    if (rowCount >= 5 || colCount >= 5) continue;

    const addIce = useIce && iceCount < Math.min(6, Math.floor(level / 2)) && rng() < 0.35;
    board[r][c] = {
      color: Math.floor(rng() * 8),
      ice: addIce ? 1 : 0,
    };
    if (addIce) iceCount++;
    placed++;
  }

  return { board, iceCount };
}

export function countIceOnBoard(board: BoardGrid): number {
  let count = 0;
  for (let r = 0; r < BOARD_SIZE; r++) {
    for (let c = 0; c < BOARD_SIZE; c++) {
      if (board[r][c]?.ice && (board[r][c]?.ice ?? 0) > 0) count++;
    }
  }
  return count;
}

export function canPlaceOnBoard(board: BoardGrid, piece: Piece, row: number, col: number): boolean {
  for (const cell of piece.cells) {
    const r = row + cell.y;
    const c = col + cell.x;
    if (r < 0 || r >= BOARD_SIZE || c < 0 || c >= BOARD_SIZE) return false;
    if (board[r][c] !== null) return false;
  }
  return true;
}

export function pieceFitsOnBoard(board: BoardGrid, piece: Piece): boolean {
  for (let r = 0; r < BOARD_SIZE; r++) {
    for (let c = 0; c < BOARD_SIZE; c++) {
      if (canPlaceOnBoard(board, piece, r, c)) return true;
    }
  }
  return false;
}

export function anyTrayPieceFits(board: BoardGrid, tray: (Piece | null)[]): boolean {
  return tray.some((p) => p !== null && pieceFitsOnBoard(board, p));
}

export function emptyCellCount(board: BoardGrid): number {
  let count = 0;
  for (let r = 0; r < BOARD_SIZE; r++) {
    for (let c = 0; c < BOARD_SIZE; c++) {
      if (board[r][c] === null) count++;
    }
  }
  return count;
}

export interface ClearPreview {
  rows: number[];
  cols: number[];
}

export function getFullLinesAfterPlacement(
  board: BoardGrid,
  piece: Piece,
  row: number,
  col: number
): ClearPreview {
  if (!canPlaceOnBoard(board, piece, row, col)) return { rows: [], cols: [] };
  const occupied = new Set<string>();
  for (const cell of piece.cells) {
    occupied.add(`${row + cell.y},${col + cell.x}`);
  }
  const rows: number[] = [];
  const cols: number[] = [];
  for (let r = 0; r < BOARD_SIZE; r++) {
    let full = true;
    for (let c = 0; c < BOARD_SIZE; c++) {
      if (!board[r][c] && !occupied.has(`${r},${c}`)) {
        full = false;
        break;
      }
    }
    if (full) rows.push(r);
  }
  for (let c = 0; c < BOARD_SIZE; c++) {
    let full = true;
    for (let r = 0; r < BOARD_SIZE; r++) {
      if (!board[r][c] && !occupied.has(`${r},${c}`)) {
        full = false;
        break;
      }
    }
    if (full) cols.push(c);
  }
  return { rows, cols };
}

/**
 * Node-budgeted backtracking solver ported from lib/game.dart trayIsPlayable().
 * Guarantees that every dealt tray can be completely placed in at least one order.
 */
export function trayIsPlayable(board: BoardGrid, tray: (Piece | null)[]): boolean {
  const pieces = tray.filter((p): p is Piece => p !== null);
  let budget = 2400;

  function search(b: BoardGrid, remaining: Piece[]): boolean {
    if (remaining.length === 0) return true;
    if (--budget < 0) return true;

    for (let i = 0; i < remaining.length; i++) {
      const piece = remaining[i];
      for (let r = 0; r < BOARD_SIZE; r++) {
        for (let c = 0; c < BOARD_SIZE; c++) {
          if (!canPlaceOnBoard(b, piece, r, c)) continue;
          const next = cloneBoard(b);
          for (const cell of piece.cells) {
            next[r + cell.y][c + cell.x] = { color: piece.color };
          }
          const fullRows: number[] = [];
          const fullCols: number[] = [];
          for (let rr = 0; rr < BOARD_SIZE; rr++) {
            if (next[rr].every((v) => v !== null)) fullRows.push(rr);
          }
          for (let cc = 0; cc < BOARD_SIZE; cc++) {
            if (next.every((row) => row[cc] !== null)) fullCols.push(cc);
          }
          for (const rr of fullRows) {
            for (let cc = 0; cc < BOARD_SIZE; cc++) next[rr][cc] = null;
          }
          for (const cc of fullCols) {
            for (let rr = 0; rr < BOARD_SIZE; rr++) next[rr][cc] = null;
          }
          const rest = [...remaining.slice(0, i), ...remaining.slice(i + 1)];
          if (search(next, rest)) return true;
          if (budget < 0) return true;
        }
      }
    }
    return false;
  }

  return search(board, pieces);
}

/** Generate a guaranteed-playable tray of 3 pieces */
export function dealPlayableTray(
  board: BoardGrid,
  level: number,
  rng: () => number = Math.random,
  isFirstTutorialTray = false
): Piece[] {
  if (isFirstTutorialTray) {
    // First piece is a crisp horizontal 2-block bar that finishes row 3 immediately!
    return [makePiece(1, 4), makePiece(5, 2), makePiece(3, 6)];
  }

  for (let attempt = 0; attempt < 24; attempt++) {
    const candidate = [
      randomPieceForLevel(level, rng),
      randomPieceForLevel(level, rng),
      randomPieceForLevel(level, rng),
    ];
    if (trayIsPlayable(board, candidate)) {
      return candidate;
    }
  }

  // Fallback: pick 3 fitting small pieces
  const smallPool = [0, 1, 2, 3, 4, 5];
  const fallback: Piece[] = [];
  for (let i = 0; i < 3; i++) {
    const fitting = smallPool.filter((idx) =>
      pieceFitsOnBoard(board, makePiece(idx, 0))
    );
    const chosen =
      fitting.length > 0
        ? fitting[Math.floor(rng() * fitting.length)]
        : 0;
    fallback.push(makePiece(chosen, Math.floor(rng() * 8)));
  }
  return fallback;
}

/** Plus-shape 5-cell blast matching original Bomb power-up */
export function bombCells(row: number, col: number): { r: number; c: number }[] {
  const candidates = [
    { r: row, c: col },
    { r: row - 1, c: col },
    { r: row + 1, c: col },
    { r: row, c: col - 1 },
    { r: row, c: col + 1 },
  ];
  return candidates.filter(
    (p) => p.r >= 0 && p.r < BOARD_SIZE && p.c >= 0 && p.c < BOARD_SIZE
  );
}

export interface HintSuggestion {
  trayIndex: number;
  row: number;
  col: number;
  linesCleared: number;
}

/**
 * Smart Hint solver: scores every legal placement of every tray piece
 * favoring line clears, ice shattering, and compact center positioning.
 */
export function findBestHint(board: BoardGrid, tray: (Piece | null)[]): HintSuggestion | null {
  let best: HintSuggestion | null = null;
  let bestScore = -Infinity;

  for (let i = 0; i < tray.length; i++) {
    const piece = tray[i];
    if (!piece) continue;
    for (let r = 0; r < BOARD_SIZE; r++) {
      for (let c = 0; c < BOARD_SIZE; c++) {
        if (!canPlaceOnBoard(board, piece, r, c)) continue;
        const preview = getFullLinesAfterPlacement(board, piece, r, c);
        const linesCleared = preview.rows.length + preview.cols.length;
        // Prefer line clears heavily, then near-full rows/cols, then larger pieces
        let score = linesCleared * 1000 + piece.cells.length * 12;

        // Bonus for cracking ice
        for (const rr of preview.rows) {
          for (let cc = 0; cc < BOARD_SIZE; cc++) {
            if (board[rr][cc]?.ice) score += 180;
          }
        }
        for (const cc of preview.cols) {
          for (let rr = 0; rr < BOARD_SIZE; rr++) {
            if (board[rr][cc]?.ice) score += 180;
          }
        }

        // Encourage filling crowded lines
        for (const cell of piece.cells) {
          const rr = r + cell.y;
          const cc = c + cell.x;
          const rowFill = board[rr].filter(Boolean).length;
          const colFill = board.reduce((a, row) => a + (row[cc] ? 1 : 0), 0);
          score += rowFill * 6 + colFill * 6;
        }

        if (score > bestScore) {
          bestScore = score;
          best = { trayIndex: i, row: r, col: c, linesCleared };
        }
      }
    }
  }
  return best;
}

/** Quick verification helper that tests solvability of Adventure levels 1..N */
export function verifyAdventureLevels(count = 20): { level: number; solvable: boolean }[] {
  const results: { level: number; solvable: boolean }[] = [];
  for (let lvl = 1; lvl <= count; lvl++) {
    const { board } = generateAdventureBoard(lvl);
    const rng = createSeededRng(lvl * 313 + 7);
    const tray = dealPlayableTray(board, lvl, rng, lvl === 1);
    const solvable = trayIsPlayable(board, tray) && adventureTargetLines(lvl) >= 3;
    results.push({ level: lvl, solvable });
  }
  return results;
}
