# Garden Hose Puzzle

Premium bronze / burgundy / parchment steampunk gear-rotation
puzzle, package `com.sajib.garden_hose_puzzle`, version 1.0.0+1.
Game #10 of the 50-game list.

## Play
Tap brass gear tiles to rotate their channels 90°. Guide the
golden key-flow from the key on the west edge to the lock on the
east edge before moves or time run out. Riveted gears (level 5+)
cannot rotate. Combo score lands after the turn animation, when
the flow visibly extends. Unlimited levels, gradually harder:
board 4x4 → 7x6, tee channels from level 6, tighter moves/time.
Boards are guaranteed solvable (solution path generated first,
then scrambled; verified levels 1–200 in
`test/clockwork_test.dart`).

## Features
- Splash → Home → How to Play → Game → Win/Lose, level select,
  coins/best
- Power-ups (rewarded TEST ads): Hint, Auto-Turn, +5 Moves, +30s;
  second chance once; banner fixed at bottom; interstitial every
  10 levels
- AdMob Google TEST ads only (real units after payment setup;
  test ads earn nothing)
- Firebase events `app=garden_hose_puzzle` to the shared
  `prism_pop_events` collection with offline queue, FCM
  token/profile for notifications
- More Games page: exactly 50 app boxes, real logo + name, remote
  Firestore `more_games` list + bundled offline fallback, tap
  opens the Play Store listing
- Separate Music/Sound toggles; background-e gele music, sfx ar
  timer pause, music resume only if its toggle is on
- Synthesized steampunk sounds + tick-tock waltz music loop
- Dashboard app-er vitore nai — dashboard owner-only alada

## Build
Flutter, Android.
`JAVA_HOME=~/jdk17 GRADLE_OPTS="-Djava.net.preferIPv4Stack=true" flutter build apk --release`
