package config

import "os"

type Config struct{ Addr, DatabaseURL, OwnerToken string }

func Load() Config {
	addr := os.Getenv("ADDR")
	if addr == "" {
		addr = ":8080"
	}
	return Config{Addr: addr, DatabaseURL: os.Getenv("DATABASE_URL"), OwnerToken: os.Getenv("OWNER_TOKEN")}
}
