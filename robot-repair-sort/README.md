# Robot Repair Sort

Premium slate / mint / coral robot-lab conveyor sorting game,
package `com.sajib.robot_repair_sort`, version 1.0.0+1.
Game #15 of the 50-game list.

## Play
Robot parts (gear, battery, antenna, wheel, chip, claw) ride the
animated lab conveyor. The front part is highlighted: tap the
glossy robot below that needs that part (its name and part icon
are shown under the robot, eyes glow in the part colour). The
part flies to the robot with a spin, then score/combo land and
particles burst. Wrong robot costs a heart (3 hearts); quick
correct sorts build the combo multiplier (x5 cap). Timer +
sorted progress bar per level. Unlimited levels, gradually
harder: part kinds / robot bins 3→6, target parts 12→60, time
per part ~4.5s→~2.2s. The part queue is generated so every part
matches a robot in play and no kind repeats 4 times in a row —
always solvable (verified in `test/robot_test.dart`). Level
Select grid unlocks the next level on every win; coins and best
score are kept on the phone.

Power-ups (rewarded TEST ad, labelled): Extra Bin (next 5 parts
accepted by any robot), Hint, Shuffle (reshuffles upcoming
parts), +30s; one second chance per level (2 hearts + 30s).
Banner ad fixed at the bottom in reserved space (never blocks
taps), interstitial every 10 levels at the level break.
Separate Music/Sound toggles; leaving the app pauses music, SFX
and the timer, resuming only if toggled on. No dashboard in the
app — the dashboard is owner-only, separate.

## Ads
Google TEST AdMob units (banner / interstitial / rewarded),
clearly labelled in-app. No real income until replaced with
real AdMob app/unit IDs after AdMob payment + app registration.

## Firebase / dashboard
Events (install, app_open, game_start, game_end, level_up,
powerup, second_chance, more_games_click, ad views, push_token)
go to the shared Firestore collection `prism_pop_events` in
project `bangla-golpo-studio`, tagged `app=robot_repair_sort`,
with an offline queue. The one multi-app dashboard reads that
collection: add/filter the `robot_repair_sort` app tag there to
see this game. FCM token is stored via the same event +
`prism_pop_users` doc, so dashboard notifications can target
this app's users.

PENDING (needs Firebase Console): register Android app
`com.sajib.robot_repair_sort` in project `bangla-golpo-studio`,
download its `google-services.json` into `android/app/`, add the
`com.google.gms.google-services` Gradle plugin, and replace
`assets/firebase_config.json` with the new app's config. Until
then the bundled config is the shared project config so
dashboard events flow; it is NOT this app's own registration,
and FCM delivery needs the real registration.
`firebase_config.json` / `google-services.json` are never
committed to GitHub.

## More Games
Separate page with exactly 50 app boxes (Mahjong Bloom ..
Firework Finale), each with its real professional logo bundled
at `assets/logos/<slug>.png` + name, in a grid; tap opens
`https://play.google.com/store/apps/details?id=com.sajib.<slug>`.
Remote Firestore collection `more_games` merges over the bundled
fallback (cached on device, works offline), so a newly published
app appears with no app update.

## Assets / build
Logo/icon from `../app-logos/robot-repair-sort.png` (launcher
mipmaps + in-app logo); synthesized WAV electronic music loop +
robot beep/clank/buzz SFX in `assets/audio/` (binaries are not
in GitHub).

```
flutter analyze && flutter test && flutter build apk --release
```
