# Starlight Sudoku

Premium purple/gold/silver observatory Sudoku (app #13 of 50).
Package `com.sajib.starlight_sudoku`, v1.0.0.

- Unique-solution puzzles, unlimited levels (clues 66 -> 27 floor,
  time 5:30 -> 3:00 floor), notes mode, combo score after star
  burst, 3 mistakes = game over.
- Rewarded TEST-ad power-ups: Hint, Reveal, Mistake Eraser, +60s;
  banner + interstitial every 10 levels; second chance.
  AdMob TEST units only until real AdMob/payment setup.
- More Games page: 50 logo+name boxes, remote Firestore
  `more_games` list + bundled offline fallback, Play Store links.
- Firebase events tagged `app=starlight_sudoku` in shared
  `prism_pop_events` collection; FCM token/profile for dashboard
  notifications. No dashboard inside the app (owner-only, separate).
- Separate Music/Sound toggles; backgrounding pauses music/sfx/timer.
