package bgtutor

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestStudyHistory(t *testing.T) {
	path := filepath.Join(t.TempDir(), "study.json")
	store := StudyStore{Path: path}
	now := time.Now()
	day := now.Format(time.DateOnly)
	cp := StudyCheckpoint{MaterialID: "study/interview", Index: 1, Status: "answered", Turns: 4, UpdatedMS: now.UnixMilli()}
	request := StudySnapshot{Device: strings.Repeat("a", 32), Seconds: map[string]int{day: 140}, Resume: &cp}
	if _, err := store.Sync(request, now); err != nil {
		t.Fatal(err)
	}
	cp.UpdatedMS--
	cp.Turns = 3
	request.Seconds[day] = 30
	got, err := store.Sync(request, now)
	if err != nil || got.Resume.Turns != 4 || got.Seconds[day] != 140 {
		t.Fatalf("replayed upload %v %v", got, err)
	}
	info, err := os.Stat(path)
	if err != nil || info.Mode().Perm() != 0600 {
		t.Fatal("private file required")
	}
	request.Seconds[day] = -1
	if _, err := store.Sync(request, now); err == nil {
		t.Fatal("accepted negative time")
	}
	request.Seconds[day] = 150
	cp.Status = "mastered"
	if _, err := store.Sync(request, now); err == nil {
		t.Fatal("timer must not grade")
	}
	cp.Status = "paused"
	if err := os.WriteFile(path, []byte("null"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := store.Sync(request, now); err == nil {
		t.Fatal("bad history overwritten")
	}
}
