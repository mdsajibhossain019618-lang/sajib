package store

import (
	"context"
	_ "embed"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed schema.sql
var schema string

type Store struct{ Pool *pgxpool.Pool }

func Open(ctx context.Context, url string) (*Store, error) {
	p, err := pgxpool.New(ctx, url)
	if err != nil {
		return nil, err
	}
	if _, err = p.Exec(ctx, schema); err != nil {
		return nil, err
	}
	return &Store{p}, nil
}

type Game struct {
	PackageID string `json:"packageId"`
	Tag       string `json:"tag"`
	Name      string `json:"name"`
	Version   string `json:"version"`
	LogoURL   string `json:"logoUrl"`
	PlayURL   string `json:"playUrl"`
	GithubURL string `json:"githubUrl"`
	InterstitialEvery int `json:"interstitialEvery"`
}
type Event struct {
	App string `json:"app"`; Type string `json:"type"`; DeviceID string `json:"deviceId"`
	AppVersion string `json:"appVersion"`; OSVersion string `json:"osVersion"`
	Score *int `json:"score,omitempty"`; Level *int `json:"level,omitempty"`; Seconds *int `json:"seconds,omitempty"`
	ClientTime *time.Time `json:"clientTime,omitempty"`; ServerTime time.Time `json:"serverTime,omitempty"`
}
type Stats struct {
	App string `json:"app"`; Users int64 `json:"users"`; Sessions int64 `json:"sessions"`
	BestScore *int `json:"bestScore"`; BestLevel *int `json:"bestLevel"`; Events int64 `json:"events"`
}
