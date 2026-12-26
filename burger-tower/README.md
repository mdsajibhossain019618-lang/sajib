# Burger Tower

Premium ketchup-red / mustard / teal retro diner burger-stacking game,
package `com.sajib.burger_tower`, version 1.0.0+1.
Game #25 of the 50-game list.

## Play
A glossy burger layer swings on an arm above the bottom bun and its ingredient
cycles through every ingredient in play. The order ticket shows the
layers needed (next one ringed): tap DROP (or tap the play area)
when the swinging ingredient matches the ticket and the layer is over
the bun. Wrong ingredient = heart loss; right ingredient dropped too far
off-centre = topple = heart loss (3 hearts). Dead centre = PERFECT.
Quick stacks build the combo multiplier (x5 cap); score banks after
the landing animation, with particles and score popups. Timer +
order progress per level. Unlimited levels, gradually harder:
ingredients 3→7, orders 3→8, layers per order 3→8, faster sway,
faster ingredient cycle, tighter time per layer. Guaranteed
completable: the needed ingredient always cycles round again and the
time budget stays above the worst cycle wait (verified for levels
1–150 in `test/scoop_test.dart`). Splash → Home (big PLAY, level /
coins / best, how-to, level select) → Game → Win/Lose (stars /
coins / score, Next / Replay / Home).

Power-ups (rewarded TEST ad, labelled): Perfect Layer (next drop
auto-matches dead centre), Remove Layer (take the next layer off
the ticket), Extra Time +20s, Hint (slow sway + highlight, 10s);
one second chance per level (2 hearts + 30s). Banner ad fixed at
the bottom in reserved space (never blocks taps), interstitial
every 10 levels at the level break. Separate Music/Sound toggles;
leaving the app pauses music, SFX and the timer, resuming music
only if toggled on. No dashboard in the app — the dashboard is
owner-only, separate.

## Ads
Google TEST AdMob units (banner / interstitial / rewarded),
clearly labelled in-app (TEST AD). No real income until replaced
with real AdMob app/unit IDs after AdMob payment + app registration.

## Firebase / dashboard
Events (install, app_open, game_start, game_end, level_up, powerup,
second_chance, more_games_click, ad views, push_token) go to the
shared Firestore collection `prism_pop_events` in the existing
Firebase project, tagged `app=burger_tower`, with an offline
queue. The one multi-app dashboard reads that collection:
add/filter the `burger_tower` app tag there to see this game.
FCM token is stored via the same event + `prism_pop_users` doc, so
dashboard notifications can target this app's users.

PENDING (needs Firebase Console): register Android app
`com.sajib.burger_tower` in the existing project, download its
`google-services.json` into `android/app/`, add the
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
Logo/icon from `../app-logos/burger-tower.png` (launcher icon at
all densities + in-app logo); synthesized WAV parlour music loop +
distinct SFX (click, drop whoosh, scoop pop, perfect sparkle,
wrong buzz, topple splat, hint, golden, tick, splash, win, lose)
in `assets/audio/` (binaries are not in GitHub).

```
flutter analyze && flutter test && flutter build apk --release
```
