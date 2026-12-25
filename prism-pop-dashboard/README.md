# My Games Dashboard (multi-app)

ONE owner dashboard for every app (Flutter, Android, package
`com.sajib.prism_pop_dashboard`, installs over the old Prism Pop
Dashboard). Prism Pop, Snake Escape and future apps all write events
tagged with an `app` field to the shared Firestore collection
`prism_pop_events` in the existing Firebase project; older Prism Pop
events without the field count as prism_pop. New apps appear in the
app selector automatically.

- App selector: Sob App / Prism Pop / Snake Escape / future apps
- Overview: players now/today/total, installs, sessions, ad views,
  best score/level, per-app panel, ad breakdown, 14-day chart
- Players: search (ID/app/phone/version), active + version filters,
  sort, pagination, per-player activity timeline
- Events: type filter, search, pagination. Clean data only (install
  first). Auto-refresh 60s. No demo data.

`assets/firebase_config.json` is not in GitHub; recreate locally.

Build: flutter build apk --release --target-platform android-arm64
