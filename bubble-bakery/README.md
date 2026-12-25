# Bubble Bakery

Premium patisserie bubble-shooter game (cream / blush / mint),
package `com.sajib.bubble_bakery`, version 1.0.0+1. Game #3 of the
50-game list.

## Play
Drag to aim (dotted trajectory, wall bounce), release to shoot a
glossy pastry bubble. Match 3+ same-flavour bubbles to pop them;
floating bubbles drop for double points. Score/combo land after the
pop animation; quick pops raise the combo multiplier (x5 cap).
Pop the level target before the timer ends. Missed shots sink a new
row down every few shots — bubbles crossing the red counter line
lose the level. Unlimited levels: more flavours (4→6), taller
start, bigger target, faster descent, tighter time. The shooter
only serves flavours still on the board, so a match is always
reachable.

Power-ups (rewarded TEST ad, labelled): Aim Guide (long bounce
trajectory), Rainbow bubble (matches any flavour), Bomb bubble
(blasts a cluster), +30s. Lose = one rewarded second chance
(clears bottom 3 rows + 30s). Banner fixed at the bottom (reserved
space, never blocks play), interstitial every 10 levels. No
dashboard inside the app — the dashboard is owner-only, separate.

## Ads (TEST)
Google official TEST app/unit IDs are in `AndroidManifest.xml` and
`lib/ads.dart`. Test ads never earn money. Replace with the owner's
real AdMob app/unit IDs after AdMob payment + app registration.

## Firebase / dashboard
Events (install, app_open, game_start, game_end, level_up, powerup,
second_chance, more_games_click, ad views, push_token) go to the
shared Firestore collection `prism_pop_events` in project
`bangla-golpo-studio`, tagged `app=bubble_bakery`, with an offline
queue. The one multi-app dashboard reads that collection:
add/filter the `bubble_bakery` app tag there to see this game. FCM
token is stored via the same event + `prism_pop_users` doc, so
dashboard notifications can target this app's users.

PENDING (needs Firebase Console): register Android app
`com.sajib.bubble_bakery` in project `bangla-golpo-studio`,
download its `google-services.json` into `android/app/`, add the
`com.google.gms.google-services` Gradle plugin, and replace
`assets/firebase_config.json` with the new app's config. Until then
the bundled config is the shared project config so dashboard events
flow; it is NOT this app's own registration, and FCM delivery needs
the real registration. `firebase_config.json` / `google-services.json`
are never committed to GitHub.

## More Games
50 research-list app boxes, glossy logo + name, tap opens
`https://play.google.com/store/apps/details?id=com.sajib.<slug>`.
Remote Firestore collection `more_games` merges over the bundled
fallback (cached on device), so a newly published app appears with
no app update.

## Assets / build
`python3 tools/generate_assets.py` regenerates icon/logo PNGs and
synthesized WAV music/SFX (binaries are not in GitHub).
Music and Sound have separate toggles; both pause in background.

```
flutter analyze && flutter test && flutter build apk --release
```
