package bgtutor

import (
	"os"
	"path/filepath"
	"testing"
)

func TestLearnerFilesRejectInvalidState(t *testing.T) {
	path := filepath.Join(t.TempDir(), "saved.json")
	nb := NewNotebook(path, nil)
	log := NewMistakeLog(path)
	tracker := NewCitizenshipTracker(path, citizenshipFixture(t))
	writes := map[string]func() error{
		"vocabulary": func() error { _, err := nb.Save(SaveRequest{Term: "нова"}); return err },
		"mistakes":   func() error { _, err := log.Log(MistakeRequest{Said: "нов", Correct: "нова"}); return err },
		"progress":   func() error { _, err := tracker.Record("guide", 1, "review", ""); return err },
	}
	for name, write := range writes {
		t.Run(name, func(t *testing.T) {
			for _, bad := range []string{
				"null", "{}",
				`{"format_version":2,"items":[]}`,
				`{"format_version":1}`,
				`{"format_version":1,"items":null,"sections":null,"exams":[]}`,
				`{"format_version":1,"items":[{"id":1,"term":"old","correct":"old","review":{"step":-1}}]}`,
				`{"format_version":2,"sections":[],"exams":[]}`,
				`{"sections":[],"exams":[]}`,
				`{"format_version":1,"sections":[]}`,
			} {
				if err := os.WriteFile(path, []byte(bad), 0600); err != nil {
					t.Fatal(err)
				}
				if err := write(); err == nil {
					t.Errorf("accepted %s", bad)
				}
				if got, err := os.ReadFile(path); err != nil || string(got) != bad {
					t.Errorf("changed file %q: %v", bad, err)
				}
			}
		})
	}
}
