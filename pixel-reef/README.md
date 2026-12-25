# Pixel Reef

Premium deep-sea conveyor pixel-clearing game (navy / cyan / coral),
package `com.sajib.pixel_reef`, version 1.0.0+1. Game #2 of the
50-game list.

## Play
A reef picture (tropical fish, turtle, starfish, seahorse, jellyfish,
whale — rotating per level) is covered by murky coloured pixel
groups. Shooters ride a conveyor belt under the board; the big FRONT
shooter clears only a connected group of its own colour. Tap a
matching group to fire and reveal the picture underneath. Wrong
colour shakes the group and costs a heart (3 hearts). Combo streaks
(clear again within 4s) multiply score, applied after the clear
animation. Timer + revealed-% progress per level, unlimited levels
(bigger picture, more colours, smaller groups, less time per group).
The shooter queue is built from the actual groups on the board, so
the front colour always has a tappable group — every level is
guaranteed playable to the end.

Power-ups (rewarded TEST ad, labelled): Hint, Rainbow Shooter (tap
any colour), Recolor (merge the smallest colour into the front
colour), +30s. Lose = one rewarded second chance. Banner fixed at
the bottom (reserved space, never blocks play), interstitial every
10 levels.

## Ads (TEST)
Google official TEST app/unit IDs are in `AndroidManifest.xml` and
`lib/ads.dart`. Test ads never earn money. Replace with the owner's
real AdMob app/unit IDs after AdMob payment + app registration.

## Firebase / dashboard
Events (install, app_open, game_start, game_end, level_up, powerup,
ad views, push_token) go to the shared Firestore collection
`prism_pop_events` in project `bangla-golpo-studio`, tagged
`app=pixel_reef`, with an offline queue. The one multi-app dashboard
reads that collection: add/filter the `pixel_reef` app tag there to
see this game. FCM token is stored via the same event +
`prism_pop_users` doc, so dashboard notifications can target this
app's users.

PENDING (needs Firebase Console): register Android app
`com.sajib.pixel_reef` in project `bangla-golpo-studio`, download its
`google-services.json` into `android/app/`, add the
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
fallback (cached on device).

## Assets / build
`python3 tools/generate_assets.py` regenerates icon/logo PNGs and
synthesized WAV music/SFX (binaries are not in GitHub).
Music and Sound have separate toggles; both pause in background.

```
flutter analyze && flutter test && flutter build apk --release
```
