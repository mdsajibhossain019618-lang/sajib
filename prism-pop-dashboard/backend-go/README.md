# Admin Dashboard Backend — Go + PostgreSQL

Firebase-er pashe notun backend. Existing dashboard/game ekhono Firebase-ei chole, kichu bhangbe na. Hosting-e tule game/dashboard-ke ei API-te point korlei quota-r jhamela sesh.

## Chalano (hosting/VPS)
1. `.env.example` copy kore `.env` banan, lomba password + token din (chat-e pathaben na).
2. `docker compose up -d --build`
3. Check: `curl http://localhost:8080/health` → `{"status":"ok"}`

## API
| Kaj | Route | Ke |
|---|---|---|
| Health | GET /health | sobai |
| Game event | POST /api/events `{app,type,deviceId,appVersion,score,level}` | game |
| More Games | GET /api/games | sobai |
| Game add/update | PUT /api/games | owner token |
| Remote config | GET /api/config/{tag} | game |
| Stats (user/session/score) | GET /api/stats | owner token |
| Event list | GET /api/events?app=prism_pop&limit=200 | owner token |
| Notification queue | POST /api/notifications | owner token |

Owner route-e header: `Authorization: Bearer <OWNER_TOKEN>`

## Baki kaj (ekhono hoy ni)
- Hosting/domain kena + HTTPS (Caddy/Nginx) — taka lagbe, malik-er siddhanto.
- Dashboard v2.5.0 APK ei API connect kora (Settings-e URL+token, Firebase fallback).
- Game-guloke event ei API-te pathano (notun APK/AAB).
- Push notification pathano: FCM worker lagbe, ekhon queue-te joma hoy.
- Purono Firebase data ana (import script pore).
