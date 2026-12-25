# Pyramid Pairs

Premium desert-ruins tile-pair matching game (sand / terracotta /
turquoise), package `com.sajib.pyramid_pairs`, version 1.0.0+1.
Game #8 of the 50-game list.

## Play
Glossy hieroglyph tiles stack in a pyramid. Bottom-row tiles are
free; matching a free pair makes them vanish and unlocks the tiles
above. Dim tiles are blocked. Wrong pair costs a heart (3 hearts).
Combo multiplier x5, score lands after the vanish animation.
Timer + cleared progress per level. Unlimited levels, gradually
harder: rows 6→9, symbols 6→12, time tightens. Boards are
guaranteed solvable (removal-order generation, verified in
`test/pyramid_test.dart` levels 1–60).

## Features
- Splash → Home → Game → Win/Lose, level select, coins/best
- Power-ups (rewarded TEST ads): Hint, Shuffle, Undo, +30s;
  second chance; banner; interstitial every 10 levels
- AdMob Google TEST ads (real units after payment setup)
- Firebase events `app=pyramid_pairs` to shared dashboard
  collection, FCM token/profile for notifications
- More Games page: 50 app boxes, real logo + name, remote
  Firestore `more_games` list + bundled fallback, Play Store tap
- Separate Music/Sound toggles; background-e gele sound bondho
- Dashboard app-er vitore nai — dashboard owner-only alada

## Build
Flutter, Android 6.0+ (minSdk 23).
`JAVA_HOME=~/jdk17 GRADLE_OPTS="-Djava.net.preferIPv4Stack=true" flutter build apk --release`
