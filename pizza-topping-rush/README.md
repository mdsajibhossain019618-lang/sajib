# Pizza Topping Rush

Premium lagoon pearl-shell pair matching game (white / seafoam /
pink), package `com.sajib.pizza_topping_rush`, version 1.0.0+1.
Game #16 of the 50-game list.

## Play
Glossy pearl shells stack in layers. Bottom-row shells are
free; matching a free same-colour pearl pair makes them vanish and
unlocks the shells above. Dim shells are blocked. Wrong pair costs a heart (3 hearts).
Combo multiplier x5, score lands after the vanish animation.
Timer + cleared progress per level. Unlimited levels, gradually
harder: rows 6→9, pearl colours 6→12, time tightens. Boards are
guaranteed solvable (removal-order generation, verified in
`test/pearl_test.dart` levels 1–60).

## Features
- Splash → Home → Game → Win/Lose, level select, coins/best
- Power-ups (rewarded TEST ads): Hint, Shuffle, Undo, +30s;
  second chance; banner; interstitial every 10 levels
- AdMob Google TEST ads (real units after payment setup)
- Firebase events `app=pizza_topping_rush` to shared dashboard
  collection, FCM token/profile for notifications
- More Games page: 50 app boxes, real logo + name, remote
  Firestore `more_games` list + bundled fallback, Play Store tap
- Separate Music/Sound toggles; background-e gele sound bondho
- Dashboard app-er vitore nai — dashboard owner-only alada

## Build
Flutter, Android 6.0+ (minSdk 23).
`JAVA_HOME=~/jdk17 GRADLE_OPTS="-Djava.net.preferIPv4Stack=true" flutter build apk --release`
