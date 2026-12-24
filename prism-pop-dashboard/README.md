# Prism Pop Dashboard

Owner dashboard app (Flutter, Android, package
`com.sajib.prism_pop_dashboard`). Reads live player events from the
game's Firebase project, Firestore collection `prism_pop_events`
(the game `com.sajib.prism_pop` writes install, app_open, game_start,
game_end, level_up, spin_win and ad events there).

Shows: players now / today / total, installs (phones with the app),
game sessions, ad views by type, best score/level, per-player list
(device, app version, OS, sessions, best score, last seen), recent
events and a 14-day activity chart. Auto-refreshes every 30 seconds;
pull the refresh button for an immediate update. No demo data.

`assets/firebase_config.json` (project id + client api key, same file
as the game) is not in GitHub; recreate it locally before building.

Build: flutter build apk --release --target-platform android-arm64
