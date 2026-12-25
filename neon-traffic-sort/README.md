# Neon Traffic Sort

Premium neon night-city traffic-sorting game (midnight violet /
electric cyan / amber), package `com.sajib.neon_traffic_sort`,
version 1.0.1+2. Game #4 of the 50-game list.

## Play
Neon cars queue in lanes under colour garages. The NEXT banner shows
the open garage colour: tap an unblocked FRONT car of that colour to
send it to its garage; score/combo land after the car arrives.
Tapping a blocked car (behind another car) or a wrong colour costs
a heart (3 hearts). Quick sorts build the combo multiplier (x5 cap).
Timer + sorted progress per level. Unlimited levels, gradually
harder: lanes 3→5, garages 3→6, cars 9→36 (deeper blocking), time
per car 5.0s→~2.2s. Generation is guaranteed solvable: cars are
dealt garage-by-garage into the shortest lanes, so the NEXT colour
is never blocked behind a later garage's car (verified by greedy
simulation of levels 1–150 in `test/traffic_test.dart`).

Power-ups (rewarded TEST ad, labelled): Extra Lane (opens a lane
and moves a blocking front car into it), Hint, Shuffle (re-deals
remaining cars, still solvable), +20s. Lose = one rewarded second
chance per level (2 hearts + 30s). Banner fixed at the bottom
(reserved space, never blocks taps), interstitial every 10 levels
at the natural break. No dashboard inside the app — the dashboard
is owner-only, separate. Backgrounding pauses music, SFX and timer;
music resumes only if its toggle is on. Music and Sound have
separate toggles.

## Ads (TEST)
Google official TEST app/unit IDs are in `AndroidManifest.xml` and
`lib/ads.dart`. Test ads never earn money. Replace with the owner's
real AdMob app/unit IDs after AdMob payment + app registration.

## Firebase / dashboard
Events (install, app_open, game_start, game_end, level_up, powerup,
second_chance, more_games_click, ad views, push_token) go to the
shared Firestore collection `prism_pop_events` in project
`bangla-golpo-studio`, tagged `app=neon_traffic_sort`, with an
offline queue. The one multi-app dashboard reads that collection:
add/filter the `neon_traffic_sort` app tag there to see this game.
FCM token is stored via the same event + `prism_pop_users` doc, so
dashboard notifications can target this app's users.

PENDING (needs Firebase Console): register Android app
`com.sajib.neon_traffic_sort` in project `bangla-golpo-studio`,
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
`assets/logos/<slug>.png` (256px) + name, in a grid; tap opens
`https://play.google.com/store/apps/details?id=com.sajib.<slug>`.
Remote Firestore collection `more_games` merges over the bundled
fallback (cached on device, works offline), so a newly published
app appears with no app update.

## Assets / build
`python3 tools/generate_assets.py` regenerates logo/icon/mipmaps and
the 50 More Games logos from `../../app-logos/`, plus synthesized
WAV music/SFX (engine rev, horn, garage chime, synthwave loop;
binaries are not in GitHub).

```
flutter analyze && flutter test && flutter build apk --release
```
