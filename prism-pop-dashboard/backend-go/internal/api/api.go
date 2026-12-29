package api

import (
	"crypto/subtle"
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"github.com/sajib/prism-pop-dashboard/backend-go/internal/store"
)

type API struct{ S *store.Store; OwnerToken string }

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	json.NewEncoder(w).Encode(v)
}
func (a *API) owner(r *http.Request) bool {
	t := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
	return a.OwnerToken != "" && subtle.ConstantTimeCompare([]byte(t), []byte(a.OwnerToken)) == 1
}
func (a *API) needOwner(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !a.owner(r) { writeJSON(w, 401, map[string]string{"error": "owner token lagbe"}); return }
		next(w, r)
	}
}

func (a *API) Routes() http.Handler {
	m := http.NewServeMux()
	m.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		if err := a.S.Pool.Ping(r.Context()); err != nil { writeJSON(w, 503, map[string]string{"status": "db down"}); return }
		writeJSON(w, 200, map[string]string{"status": "ok"})
	})
	// Game theke event (install/app_open/game_start/game_end/ad/crash)
	m.HandleFunc("POST /api/events", func(w http.ResponseWriter, r *http.Request) {
		var e store.Event
		if json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<20)).Decode(&e) != nil || e.App == "" || e.Type == "" {
			writeJSON(w, 400, map[string]string{"error": "app ar type lagbe"}); return
		}
		_, err := a.S.Pool.Exec(r.Context(),
			`INSERT INTO events(app,type,device_id,app_version,os_version,score,level,seconds,client_time) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
			e.App, e.Type, e.DeviceID, e.AppVersion, e.OSVersion, e.Score, e.Level, e.Seconds, e.ClientTime)
		if err != nil { writeJSON(w, 500, map[string]string{"error": "save hoy ni"}); return }
		writeJSON(w, 201, map[string]string{"status": "saved"})
	})
	// More Games list (public)
	m.HandleFunc("GET /api/games", func(w http.ResponseWriter, r *http.Request) {
		rows, err := a.S.Pool.Query(r.Context(), `SELECT package_id,tag,name,version,logo_url,play_url,github_url,interstitial_every FROM games ORDER BY name`)
		if err != nil { writeJSON(w, 500, map[string]string{"error": "load hoy ni"}); return }
		defer rows.Close()
		games := []store.Game{}
		for rows.Next() { var g store.Game; rows.Scan(&g.PackageID, &g.Tag, &g.Name, &g.Version, &g.LogoURL, &g.PlayURL, &g.GithubURL, &g.InterstitialEvery); games = append(games, g) }
		writeJSON(w, 200, games)
	})
	// Game add/update (owner)
	m.HandleFunc("PUT /api/games", a.needOwner(func(w http.ResponseWriter, r *http.Request) {
		var g store.Game
		if json.NewDecoder(r.Body).Decode(&g) != nil || g.PackageID == "" || g.Name == "" {
			writeJSON(w, 400, map[string]string{"error": "packageId ar name lagbe"}); return
		}
		if g.Tag == "" { g.Tag = strings.TrimPrefix(g.PackageID, "com.sajib.") }
		if g.InterstitialEvery == 0 { g.InterstitialEvery = 10 }
		_, err := a.S.Pool.Exec(r.Context(),
			`INSERT INTO games(package_id,tag,name,version,logo_url,play_url,github_url,interstitial_every) VALUES($1,$2,$3,$4,$5,$6,$7,$8)
			 ON CONFLICT(package_id) DO UPDATE SET tag=$2,name=$3,version=$4,logo_url=$5,play_url=$6,github_url=$7,interstitial_every=$8,updated_at=now()`,
			g.PackageID, g.Tag, g.Name, g.Version, g.LogoURL, g.PlayURL, g.GithubURL, g.InterstitialEvery)
		if err != nil { writeJSON(w, 500, map[string]string{"error": "save hoy ni"}); return }
		writeJSON(w, 200, g)
	}))
	// Remote config (public read)
	m.HandleFunc("GET /api/config/{tag}", func(w http.ResponseWriter, r *http.Request) {
		var every int
		err := a.S.Pool.QueryRow(r.Context(), `SELECT interstitial_every FROM games WHERE tag=$1`, r.PathValue("tag")).Scan(&every)
		if err != nil { every = 10 }
		writeJSON(w, 200, map[string]int{"interstitialEvery": every})
	})
	// Dashboard stats (owner) — quota nai, SQL diye hisab
	m.HandleFunc("GET /api/stats", a.needOwner(func(w http.ResponseWriter, r *http.Request) {
		rows, err := a.S.Pool.Query(r.Context(), `
			SELECT app, count(DISTINCT device_id) FILTER (WHERE type='install'),
			       count(*) FILTER (WHERE type='game_start'), max(score), max(level), count(*)
			FROM events GROUP BY app ORDER BY app`)
		if err != nil { writeJSON(w, 500, map[string]string{"error": "load hoy ni"}); return }
		defer rows.Close()
		out := []store.Stats{}
		for rows.Next() { var s store.Stats; rows.Scan(&s.App, &s.Users, &s.Sessions, &s.BestScore, &s.BestLevel, &s.Events); out = append(out, s) }
		writeJSON(w, 200, out)
	}))
	m.HandleFunc("GET /api/events", a.needOwner(func(w http.ResponseWriter, r *http.Request) {
		limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
		if limit <= 0 || limit > 2000 { limit = 200 }
		rows, err := a.S.Pool.Query(r.Context(),
			`SELECT app,type,device_id,app_version,os_version,score,level,seconds,client_time,server_time FROM events WHERE ($1='' OR app=$1) ORDER BY server_time DESC LIMIT $2`,
			r.URL.Query().Get("app"), limit)
		if err != nil { writeJSON(w, 500, map[string]string{"error": "load hoy ni"}); return }
		defer rows.Close()
		out := []store.Event{}
		for rows.Next() { var e store.Event; rows.Scan(&e.App, &e.Type, &e.DeviceID, &e.AppVersion, &e.OSVersion, &e.Score, &e.Level, &e.Seconds, &e.ClientTime, &e.ServerTime); out = append(out, e) }
		writeJSON(w, 200, out)
	}))
	// Notification queue (owner) — push pathano alada worker/FCM lagbe
	m.HandleFunc("POST /api/notifications", a.needOwner(func(w http.ResponseWriter, r *http.Request) {
		var n struct{ App, Title, Body string }
		if json.NewDecoder(r.Body).Decode(&n) != nil || n.Title == "" { writeJSON(w, 400, map[string]string{"error": "title lagbe"}); return }
		if n.App == "" { n.App = "all" }
		a.S.Pool.Exec(r.Context(), `INSERT INTO notification_queue(app,title,body) VALUES($1,$2,$3)`, n.App, n.Title, n.Body)
		writeJSON(w, 201, map[string]string{"status": "queued"})
	}))
	return m
}
