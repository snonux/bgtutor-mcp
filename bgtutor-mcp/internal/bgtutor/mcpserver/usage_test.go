package mcpserver

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestUsageSync(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "citizenship-progress", "api-usage.json")
	newHandler := func() http.Handler { return Handler(New(dir), HTTPOptions{Token: "secret", UsagePath: path}) }
	handler := newHandler()
	send := func(token, body string, status int) string {
		t.Helper()
		req := httptest.NewRequest(http.MethodPost, "/usage", strings.NewReader(body))
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("got %d, want %d: %s", w.Code, status, w.Body.String())
		}
		return strings.TrimSpace(w.Body.String())
	}
	day := time.Now().UTC().Format(time.DateOnly)
	snapshot := func(device string, tokens int) string {
		return fmt.Sprintf(`{"device":"%s","days":{"%s":{"usd":0.5,"tokens":%d,"partial":false}}}`, strings.Repeat(device, 32), day, tokens)
	}
	send("", snapshot("a", 10), 401)
	send("secret", snapshot("a", -1), 400)
	send("secret", strings.Replace(snapshot("a", 1), day, "oops", 1), 400)
	send("secret", strings.Replace(snapshot("a", 1), "tokens", "key", 1), 400)
	for _, n := range []int{10, 10, 5} {
		if got := send("secret", snapshot("a", n), 200); got != `{"others":{}}` {
			t.Fatal(got)
		}
	}
	handler = newHandler()
	if got := send("secret", snapshot("b", 20), 200); !strings.Contains(got, `"tokens":10`) {
		t.Fatal(got)
	}
	if got := send("secret", snapshot("a", 10), 200); !strings.Contains(got, `"tokens":20`) {
		t.Fatal(got)
	}
	if err := os.WriteFile(path, []byte("null"), 0600); err != nil {
		t.Fatal(err)
	}
	send("secret", snapshot("a", 15), 500)
	if data, err := os.ReadFile(path); err != nil || string(data) != "null" {
		t.Fatal("overwrote invalid usage store")
	}
}
