package mcpserver

import (
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

func TestConversationLifecycle(t *testing.T) {
	dir := citizenshipData(t)
	client := citizenshipConnect(t, dir)
	invoke := func(name string, in map[string]any) map[string]any {
		t.Helper()
		out, bad := call(t, client, name, in)
		if bad {
			t.Fatalf("%s failed: %v", name, out)
		}
		return out
	}
	if len(invoke("list_scenarios", nil)["scenarios"].([]any)) != 30 {
		t.Fatal("expected 30 scenes")
	}
	for _, invalid := range []map[string]any{{"scenario": "unknown"}, {"scenario": "free", "level": "A3"}, {"scenario": "market", "style": "invalid"}, {"scenario": "weak", "corrections": "invalid"}} {
		if _, bad := call(t, client, "start_conversation", invalid); !bad {
			t.Fatal("invalid options accepted")
		}
	}
	invoke("log_mistake", map[string]any{"said": "нов книга", "correct": "нова книга", "meaning": "new book", "category": "grammar"})
	weak := invoke("start_conversation", map[string]any{"scenario": "weak"})
	if weak["scene"].(map[string]any)["focus"] != "agreement" || weak["practice"].([]any)[0] != "нова книга" {
		t.Fatal("adaptive practice")
	}
	started := invoke("start_conversation", map[string]any{"scenario": "restaurant", "corrections": "silent"})
	talk := started["talk"].(map[string]any)
	if talk["options"].(map[string]any)["level"] != "A2" {
		t.Fatal("initial level")
	}
	line := invoke("introduce_complication", map[string]any{"scenario": "restaurant", "number": 1})
	if line["line"] != started["scene"].(map[string]any)["twist"] {
		t.Fatal("incorrect twist")
	}
	talk["complication"] = 1
	cp := map[string]any{"talk": talk, "material_id": "talk/restaurant", "index": 0, "turns": 3, "prompt": "На какво име е?", "status": "awaiting_answer", "updated_ms": time.Now().UnixMilli()}
	request := map[string]any{"resume": cp}
	invoke("save_conversation_progress", request)
	client = citizenshipConnect(t, dir)
	resumed := invoke("resume_conversation", nil)
	if resumed["talk"].(map[string]any)["id"] != talk["id"] || resumed["resume"].(map[string]any)["prompt"] != cp["prompt"] {
		t.Fatal("resume")
	}
	if invoke("get_citizenship_plan", nil)["resume"] != nil {
		t.Fatal("changed citizenship progress")
	}
	feedback := map[string]any{"session_id": talk["id"], "confidence": "support", "comprehension": "steady", "feedback": "Упражнявай учтиви форми."}
	for range 2 {
		invoke("finish_conversation", feedback)
	}
	invoke("save_conversation_progress", request)
	stats := invoke("get_conversation_stats", nil)
	if stats["sessions"] != float64(1) || stats["suggested_level"] != "A1" || stats["resume"] != nil {
		t.Fatal("feedback, idempotency or late checkpoint")
	}
}

func TestStandaloneConversation(t *testing.T) {
	dir := t.TempDir()
	server, err := NewWithMode(dir, "conversation")
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	a, b := mcp.NewInMemoryTransports()
	srv, err := server.Connect(ctx, a, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = srv.Close() }()
	client, err := mcp.NewClient(&mcp.Implementation{Name: "test"}, nil).Connect(ctx, b, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = client.Close() }()
	tools, err := client.ListTools(ctx, nil)
	if err != nil || len(tools.Tools) != 19 {
		t.Fatal("standalone tools")
	}
	if _, bad := call(t, client, "start_conversation", map[string]any{"scenario": "free", "topic": "пътувания"}); bad {
		t.Fatal("standalone free conversation")
	}
	if err = os.Mkdir(filepath.Join(dir, "conversations"), 0755); err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(filepath.Join(dir, "conversations", "scenarios.json"), []byte("[]"), 0644); err != nil {
		t.Fatal(err)
	}
	if _, err = NewWithMode(dir, "conversation"); err == nil {
		t.Fatal("empty override accepted")
	}
}
