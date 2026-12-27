package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"

	"imageService/app"
)

func TestPublicHealthPath(t *testing.T) {
	data, err := os.ReadFile("hosting.json")
	if err != nil {
		t.Fatal(err)
	}
	var manifest struct {
		Services map[string]struct {
			HealthPath string `json:"health_path"`
		} `json:"services"`
	}
	if err := json.Unmarshal(data, &manifest); err != nil {
		t.Fatal(err)
	}
	path := manifest.Services["image-service"].HealthPath
	if path == "" {
		t.Fatal("missing public health path")
	}
	// The public probe checks the first response without following redirects.
	response := httptest.NewRecorder()
	app.Handler().ServeHTTP(response, httptest.NewRequest(http.MethodGet, path, nil))
	if response.Code != http.StatusOK {
		t.Fatalf("GET %s returned %d, want 200", path, response.Code)
	}

	if len(response.Result().Cookies()) != 0 {
		t.Fatal("health probe created a session cookie")
	}
}

func TestLoginPage(t *testing.T) {
	response := httptest.NewRecorder()
	app.Handler().ServeHTTP(response, httptest.NewRequest(http.MethodGet, "/login/send-link", nil))
	if response.Code != http.StatusOK {
		t.Fatalf("login page returned %d, want 200", response.Code)
	}
}
