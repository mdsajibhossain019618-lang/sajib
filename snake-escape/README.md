# Snake Escape

Tangled snake puzzle (Flutter, Android). Snakes are coiled together,
heads pointing outward; tap a snake whose lane to the edge is clear
and it slithers out along its coils. Blocked tap costs a life (3).

- Splash -> Home (PLAY, Spin & Win, unlimited level select) -> Game -> End
- Unlimited levels: Level 1 starts with 10 snakes, +1 snake every
  level; snakes get thinner and shorter as levels rise, nest grows,
  tangles tighten. Countdown timer opposite the score; finish before
  it ends.
- Premium glossy snakes (gradient 3D body, scale bands, blinking eyes,
  flicking forked tongue), jungle nest, rotating rainbow border.
- Sound: separate background music + SFX (escape whoosh, hiss, blocked
  thud, win/lose/coin/tick), independent Music/Sound toggles.
- AdMob TEST ads: banner, interstitial every 10 levels, rewarded for
  Hint / Undo / Re-tangle / Spin / +30 sec / extra life. Replace test
  unit ids in lib/ads.dart + AndroidManifest app id after AdMob payment
  setup and real app registration.
- Firebase: events tagged `app: snake_escape` go to the shared Firestore
  collection `prism_pop_events` in the existing project, so the ONE
  owner dashboard controls every app. Offline events queue and retry.
  `assets/firebase_config.json` is not in GitHub; recreate it locally
  from the Firebase console before building. Android app
  com.sajib.snake_escape is registered in Firebase; its
  google-services.json lives in android/app/ locally and is
  also not in GitHub.

Build: flutter build apk --release --target-platform android-arm64
