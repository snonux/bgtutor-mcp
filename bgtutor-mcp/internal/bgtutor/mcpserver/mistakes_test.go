package mcpserver

import (
	"strings"
	"testing"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

// A mistake logged in one session must come back as a quiz in a later one.
func TestMistakeQuizAcrossSessions(t *testing.T) {
	dataDir := citizenshipData(t)
	first := citizenshipConnect(t, dataDir)
	logged, isErr := call(t, first, "log_mistake", map[string]any{
		"said": "Той ми вижда", "correct": "Той ме вижда", "meaning": "He sees me",
		"category": "grammar", "rule": "direct object: ме, not ми"})
	if isErr || logged["status"] != "logged" {
		t.Fatalf("log_mistake: %v", logged)
	}

	later := citizenshipConnect(t, dataDir)
	quiz, _ := call(t, later, "get_mistake_quiz", nil)
	if quiz["due_count"] != float64(1) {
		t.Fatalf("get_mistake_quiz: %v", quiz)
	}
	m := quiz["mistakes"].([]any)[0].(map[string]any)
	if m["meaning"] != "He sees me" || m["said"].([]any)[0] != "Той ми вижда" {
		t.Errorf("mistake: %v", m)
	}
	if bad, isErr := call(t, later, "record_mistake_review", map[string]any{"id": m["id"], "result": "recalled"}); isErr {
		t.Fatalf("record_mistake_review: %v", bad)
	}
	quiz, _ = call(t, later, "get_mistake_quiz", nil)
	if quiz["due_count"] != float64(0) || quiz["next_due_at"] == nil {
		t.Errorf("quiz after recall: %v", quiz)
	}
	list, _ := call(t, later, "list_mistakes", map[string]any{"category": "grammar"})
	if list["total_matching"] != float64(1) {
		t.Errorf("list_mistakes: %v", list)
	}
	if bad, isErr := call(t, later, "delete_mistake", map[string]any{"id": m["id"]}); isErr {
		t.Fatalf("delete_mistake: %v", bad)
	}
	if bad, isErr := call(t, later, "delete_mistake", map[string]any{"id": m["id"]}); !isErr {
		t.Errorf("second delete: %v", bad)
	}
}

func TestInstructionsCoverMistakes(t *testing.T) {
	podcast, err := connect(t, "", "")
	if err != nil {
		t.Fatal(err)
	}
	for mode, cs := range map[string]*mcp.ClientSession{"podcast": podcast, "citizenship": citizenshipConnect(t, citizenshipData(t))} {
		for _, want := range []string{"log_mistake", "get_mistake_quiz", "record_mistake_review", "Never say the wrong version"} {
			if !strings.Contains(cs.InitializeResult().Instructions, want) {
				t.Errorf("%s instructions lack %q", mode, want)
			}
		}
	}
}
