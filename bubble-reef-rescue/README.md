# Bubble Reef Rescue

Premium aqua / peach / lavender lagoon bubble-cluster rescue game,
package `com.sajib.bubble_reef_rescue`, version 1.0.0+1.
Game #9 of the 50-game list.

## Play
Glossy bubbles fill the reef. Tap a connected same-colour cluster
of 3+ to pop it; bubbles above fall and new ones refill. Some
bubbles trap a sea friend (fish / turtle / starfish) — pop their
cluster to free them. Free the target number of friends before
moves or time run out. Combo score x5 lands after the pop
animation. Unlimited levels, gradually harder: colours 3→6,
target up. Boards are guaranteed playable (planted clusters,
dead-board reshuffle, a friend always reachable; verified in
`test/reef_test.dart`).

## Features
- Splash → Home → How to Play → Game → Win/Lose, level select,
  coins/best
- Power-ups (rewarded TEST ads): Bomb, Rainbow, +5 Moves, Hint;
  second chance once; banner fixed at bottom; interstitial every
  10 levels
- AdMob Google TEST ads only (real units after payment setup;
  test ads earn nothing)
- Firebase events `app=bubble_reef_rescue` to the shared
  `prism_pop_events` collection with offline queue, FCM
  token/profile for notifications
- More Games page: exactly 50 app boxes, real logo + name, remote
  Firestore `more_games` list + bundled offline fallback, tap
  opens the Play Store listing
- Separate Music/Sound toggles; background-e gele music, sfx ar
  timer pause, music resume only if its toggle is on
- Synthesized sounds + lagoon music loop
- Dashboard app-er vitore nai — dashboard owner-only alada

## Build
Flutter, Android.
`JAVA_HOME=~/jdk17 GRADLE_OPTS="-Djava.net.preferIPv4Stack=true" flutter build apk --release`
