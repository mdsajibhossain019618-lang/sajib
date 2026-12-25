# Candy Conveyor

Premium indigo night-river lantern-sorting game (indigo / orange /
teal), package `com.sajib.candy_conveyor`, version 1.0.0+1.
Game #6 of the 50-game list.

## Play
Glowing lanterns queue in river channels under colour docks. The
NEXT banner shows the open dock colour: tap an unblocked FRONT
lantern of that colour to float it to its dock; score/combo land
after the lantern arrives. Tapping a blocked lantern (behind
another) or a wrong colour costs a heart (3 hearts). Quick docks
build the combo multiplier (x5 cap). Timer + docked progress per
level. Unlimited levels, gradually harder: channels 3→5, docks
3→6, lanterns 9→36 (deeper blocking), time per lantern
5.0s→~2.2s. Generation is guaranteed solvable: lanterns are dealt
dock-by-dock into the shortest channels, so the NEXT colour is
never blocked behind a later dock's lantern (verified by greedy
simulation of levels 1–150 in `test/lantern_test.dart`).

Power-ups (rewarded TEST ad, labelled): Extra Dock (opens a
channel), Hint, Shuffle, +20s; one second chance per level
(2 hearts + 30s). Banner ad fixed at the bottom in reserved
space (never blocks taps), interstitial every 10 levels at the
level break. Separate Music/Sound toggles; leaving the app
pauses music, SFX and the timer, resuming only if toggled on.
No dashboard in the app — the dashboard is owner-only, separate.

## Ads
Google TEST AdMob units (banner / interstitial / rewarded),
clearly labelled in-app. No real income until replaced with
real AdMob app/unit IDs after AdMob payment + app registration.

## Firebase / dashboard
Events (install, app_open, game_start, game_end, level_up, powerup,
second_chance, more_games_click, ad views, push_token) go to the
shared Firestore collection `prism_pop_events` in project
`bangla-golpo-studio`, tagged `app=candy_conveyor`, with an
offline queue. The one multi-app dashboard reads that collection:
add/filter the `candy_conveyor` app tag there to see this game.
FCM token is stored via the same event + `prism_pop_users` doc, so
dashboard notifications can target this app's users.

PENDING (needs Firebase Console): register Android app
`com.sajib.candy_conveyor` in project `bangla-golpo-studio`,
download its `google-services.json` into `android/app/`, add the
`com.google.gms.google-services` Gradle plugin, and replace
`assets/firebase_config.json` with the new app's config. Until then
the bundled config is the shared project config so dashboard events
flow; it is NOT this app's own registration, and FCM delivery needs
the real registration. `firebase_config.json` / `google-services.json`
are never committed to GitHub.

## More Games
Separate page with exactly 50 app boxes (Mahjong Bloom .. Firework
Finale), each with its real professional logo bundled at
`assets/logos/<slug>.png` + name, in a grid; tap opens
`https://play.google.com/store/apps/details?id=com.sajib.<slug>`.
Remote Firestore collection `more_games` merges over the bundled
fallback (cached on device, works offline), so a newly published
app appears with no app update.

## Assets / build
Logo/icon from `../app-logos/lantern-river.png`; synthesized WAV
pentatonic music loop + chime/splash SFX in `assets/audio/`
(binaries are not in GitHub).

```
flutter analyze && flutter test && flutter build apk --release
```
