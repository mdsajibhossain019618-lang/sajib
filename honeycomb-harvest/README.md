# Honeycomb Harvest

Premium amber/cream/green bee-meadow hex chain puzzle (app #29).
Package `com.sajib.honeycomb_harvest`, version 1.0.0+1.

- 7x8 hex board: tap a connected same-colour chain of 3+ to harvest
  honey and fill the jar before moves/timer run out. Short chain
  shakes with a toast and loses no move. Combo up to x5, score lands
  after the pop animation. Gravity + refill, dead-board auto
  reshuffle, colours 3 -> 6, unlimited guaranteed-playable levels.
- Screens: splash -> home -> level select / how-to -> game ->
  pause / win / lose. Coins + best score saved locally. Separate
  Music/Sound toggles; background pauses music, SFX and the timer.
- Power-ups via rewarded TEST ads: Bee Bomb, Rainbow Comb, Shuffle,
  +5 Moves; one Second Chance per level. Fixed reserved banner,
  interstitial every 10 levels. AdMob TEST units only.
- More Games: separate page, exactly 50 boxes with real logos,
  remote Firestore `more_games` + offline bundled fallback, tap opens
  the Play Store listing.
- Firebase events tagged `app=honeycomb_harvest` in the shared
  `prism_pop_events` collection with an offline queue; FCM token /
  profile for dashboard targeting. No dashboard inside the app.
- Synthesized meadow music + SFX (distinct to this game).

Build: `flutter analyze`, `flutter test`, release APK via the
offline cached Gradle method.
