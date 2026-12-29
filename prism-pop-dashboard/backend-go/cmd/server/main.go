package main

import (
	"context"
	"log"
	"net/http"
	"time"

	"github.com/sajib/prism-pop-dashboard/backend-go/internal/api"
	"github.com/sajib/prism-pop-dashboard/backend-go/internal/config"
	"github.com/sajib/prism-pop-dashboard/backend-go/internal/store"
)

func main() {
	cfg := config.Load()
	if cfg.DatabaseURL == "" { log.Fatal("DATABASE_URL nai") }
	if cfg.OwnerToken == "" { log.Fatal("OWNER_TOKEN nai — secret chara cholbe na") }
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	s, err := store.Open(ctx, cfg.DatabaseURL)
	if err != nil { log.Fatal(err) }
	log.Println("Sajib dashboard backend cholche", cfg.Addr)
	log.Fatal(http.ListenAndServe(cfg.Addr, (&api.API{S: s, OwnerToken: cfg.OwnerToken}).Routes()))
}
