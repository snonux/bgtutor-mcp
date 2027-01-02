package mcpserver

import (
	"encoding/json"
	"io"
	"net/http"
	"time"

	"git.buetow.org/bgtutor-mcp/internal/bgtutor"
)

// Keep billing data out of model-visible MCP tools and conversation history.
func usageHandler(path string) http.Handler {
	store := &bgtutor.UsageStore{Path: path}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384))
		decoder.DisallowUnknownFields()
		var snapshot bgtutor.UsageSnapshot
		if decoder.Decode(&snapshot) != nil || decoder.Decode(new(any)) != io.EOF || !snapshot.Valid() {
			http.Error(w, "invalid usage snapshot", http.StatusBadRequest)
			return
		}
		others, err := store.Merge(snapshot, time.Now())
		if err != nil {
			http.Error(w, "usage sync unavailable", http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]bgtutor.UsageDays{"others": others})
	})
}
