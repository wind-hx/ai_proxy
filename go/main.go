package main

import (
	"log"

	"github.com/LangQi99/Openai2Anthropic/internal/config"
	"github.com/LangQi99/Openai2Anthropic/internal/gateway"
)

func main() {
	configPath, err := config.ExecutableConfigPath()
	if err != nil {
		log.Fatalf("resolve config path: %v", err)
	}

	store, err := config.NewStore(configPath)
	if err != nil {
		log.Fatalf("load config: %v", err)
	}
	log.Printf("config loaded from %s", configPath)

	app := gateway.NewServer(store)
	if err := app.ListenAndServe(); err != nil {
		log.Fatalf("server stopped: %v", err)
	}
}
