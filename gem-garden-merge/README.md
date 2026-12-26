# Gem Garden Merge

Premium crystal-greenhouse merge game (emerald / gold / cream),
package `com.sajib.gem_garden_merge`, version 1.0.0+1. Game #5 of
the 50-game list.

## Play
5x4 garden board, 8 gem tiers (Sprout Quartz → Crown Diamond).
Tap or drag two same-tier gems together to merge them into the
next tier; drag onto an empty cell to move. Customers order a
specific tier — tap their glowing card to deliver it. Grow Gem
costs 1 energy per new gem. Score/combo bank after the merge pop
animation; merges within 5s raise the combo multiplier (x5 cap).
Wrong-tier taps and full-board grow attempts cost nothing.
Unlimited levels: more customers (3→5), higher-tier orders, and a
tighter energy slack — but the energy budget is always above the
worst-case need (merging preserves gem value, so the proof is
exact and unit-tested for levels 1-99), so every level is
guaranteed winnable without power-ups. Lose only when truly stuck
(no energy and no order reachable by merging, or a full board with
no pair and no deliverable order).

Power-ups (rewarded TEST ad, labelled): Extra Item (free tier 2/3
gem), Remove (tap a gem to clear it), Shuffle (rearrange; nudges a
merge pair into existence if none), +10 Energy. Lose = one
rewarded second chance (+10 energy, clears 4 lowest gems). Banner
fixed at the bottom (reserved space, never blocks play),
interstitial every 10 levels. No dashboard inside the app — the
dashboard is owner-only, separate.

## Ads (TEST)
Google official TEST app/unit IDs are in `AndroidManifest.xml` and
`lib/ads.dart`. Test ads never earn money. Replace with the owner's
real AdMob app/unit IDs after AdMob payment + app registration.

## Firebase / dashboard
Events (install, app_open, game_start, game_end, level_up,
order_delivered, powerup, second_chance, more_games_click, ad
views, push_token) go to the shared Firestore collection
`prism_pop_events` in project `bangla-golpo-studio`, tagged
`app=gem_garden_merge`, with an offline queue. The one multi-app
dashboard reads that collection: add/filter the
`gem_garden_merge` app tag there to see this game. FCM token is
stored via the same event + `prism_pop_users` doc, so dashboard
notifications can target this app's users.

PENDING (needs Firebase Console): register Android app
`com.sajib.gem_garden_merge` in project `bangla-golpo-studio`,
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
Logo/icon: `assets/logo.png` + `assets/icon.png` (owner logo,
`app-logos/gem-garden-merge.png`), launcher icons in all mipmap
densities. `python3 tools/generate_assets.py` regenerates the
launcher icons from the logo and the synthesized WAV music/SFX
(binaries are not in GitHub). Music and Sound have separate
toggles; both pause in background, resume only if toggled on.

```
flutter analyze && flutter test && flutter build apk --release
```
