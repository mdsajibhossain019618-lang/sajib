# Sajib Dashboard Universal SDK

Jekono language/framework-er app theke My Games Dashboard-e data pathano jabe.
Kono bisesh SDK lagbe na — sudhu HTTPS POST (Firestore REST).

## Niyom (sob language-e ek)
- Endpoint: `POST https://firestore.googleapis.com/v1/projects/bangla-golpo-studio/databases/(default)/documents/prism_pop_events?key=YOUR_FIREBASE_API_KEY`
- Prothombar app khulle `install`, protibar `app_open`, khela suru `game_start`,
  sesh `game_end` (score/level soho), ad dekhle `ad_banner` / `ad_interstitial` / `ad_rewarded`, crash hole `crash`.
- Fields: `app` (tag, jemon `prism_pop`), `type`, `deviceId` (phone-e banano sthayi id),
  `appVersion`, `clientTime` (UTC ISO), `score`, `level`.
- Dashboard sudhu install-hoa device-er data dekhay, tai `install` pathano must.
- Package name dashboard-e add korun (Game add/update), version miliye rakhun.

## More Games + Remote Config (porun)
- `GET .../documents/more_games?pageSize=200&key=...` — sob game-er nam/logo/version.
- `GET .../documents/remote_config/{app_tag}?key=...`, na pele
  `GET .../documents/more_games/{packageId}?key=...` theke `interstitialEvery` nin, default 10.

## File gulo
- `sajib_dashboard.dart` Flutter/Dart
- `SajibDashboard.kt` Kotlin/Java Android
- `sajib-dashboard.js` React Native / Web / Node
- `SajibDashboard.cs` Unity
- `sajib_dashboard.gd` Godot
- `sajib_dashboard.py` Python / onno jekono (REST)
