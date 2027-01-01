package bgtutor

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func mistakeLog(t *testing.T) (*MistakeLog, *time.Time) {
	t.Helper()
	clock := time.Date(2026, 12, 23, 18, 0, 0, 0, time.UTC)
	l := NewMistakeLog(filepath.Join(t.TempDir(), "vocabulary", "mistakes.json"))
	l.now = func() time.Time { return clock }
	return l, &clock
}

func logMistake(t *testing.T, l *MistakeLog, req MistakeRequest) *MistakeResult {
	t.Helper()
	res, err := l.Log(req)
	if err != nil {
		t.Fatal(err)
	}
	return res
}

func quizPhrases(t *testing.T, l *MistakeLog) []string {
	t.Helper()
	q, err := l.Quiz(DrillRequest{})
	if err != nil {
		t.Fatal(err)
	}
	phrases := []string{}
	for _, m := range q.Mistakes {
		phrases = append(phrases, m.Correct)
	}
	return phrases
}

func TestMistakesComeBackInQuizzes(t *testing.T) {
	l, clock := mistakeLog(t)
	him := logMistake(t, l, MistakeRequest{Said: "Той ми вижда", Correct: "Той ме вижда", Category: "grammar"}).Mistake
	*clock = clock.Add(time.Minute)
	all := logMistake(t, l, MistakeRequest{Said: "всички бабите", Correct: "всички баби"}).Mistake
	wantTerms(t, quizPhrases(t, l), "Той ме вижда", "всички баби")

	// A miss goes to the back of the queue but stays in this session.
	*clock = clock.Add(time.Minute)
	if _, err := l.Review(him.ID, "Missed"); err != nil {
		t.Fatal(err)
	}
	wantTerms(t, quizPhrases(t, l), "всички баби", "Той ме вижда")
	for _, id := range []int{him.ID, all.ID} {
		if _, err := l.Review(id, ReviewRecalled); err != nil {
			t.Fatal(err)
		}
	}
	wantTerms(t, quizPhrases(t, l))
	*clock = clock.Add(23 * time.Hour)
	wantTerms(t, quizPhrases(t, l), "Той ме вижда", "всички баби")
}

func TestRepeatedMistakeIsCountedAndDueAgain(t *testing.T) {
	l, clock := mistakeLog(t)
	first := logMistake(t, l, MistakeRequest{Said: "Той ми вижда", Correct: "Той ме вижда", Category: "Grammar", Rule: "ме, not ми"})
	if first.Status != "logged" || first.Mistake.Category != "grammar" {
		t.Fatalf("first: %+v", first)
	}
	if _, err := l.Review(first.Mistake.ID, ReviewRecalled); err != nil {
		t.Fatal(err)
	}
	*clock = clock.Add(time.Hour)
	wantTerms(t, quizPhrases(t, l))

	// Speech recognition varies case and punctuation; that is the same phrase.
	logMistake(t, l, MistakeRequest{Said: "той ми  вижда.", Correct: "той ме вижда!"})
	again := logMistake(t, l, MistakeRequest{Said: "Той мен вижда", Correct: "Той ме вижда"})
	m := again.Mistake
	if again.Status != "made_again" || m.TimesMade != 3 || m.Category != "grammar" || m.Rule != "ме, not ми" {
		t.Errorf("again: %+v", again)
	}
	wantTerms(t, m.Said, "Той ми вижда", "Той мен вижда")
	wantTerms(t, quizPhrases(t, l), "Той ме вижда")
}

func TestListAndDeleteMistakes(t *testing.T) {
	l, clock := mistakeLog(t)
	a := logMistake(t, l, MistakeRequest{Said: "a", Correct: "аз съм", Category: "grammar"}).Mistake
	*clock = clock.Add(time.Minute)
	logMistake(t, l, MistakeRequest{Said: "Го виждам", Correct: "Виждам го", Category: "word order", Meaning: "I see him"})
	for _, tc := range []struct {
		req  MistakeListRequest
		want int
	}{
		{MistakeListRequest{}, 2}, {MistakeListRequest{Query: "ГО ВИЖДАМ"}, 1}, {MistakeListRequest{Query: "see him"}, 1},
		{MistakeListRequest{Category: "grammar"}, 1}, {MistakeListRequest{Category: "pronunciation"}, 0},
	} {
		res, err := l.List(tc.req)
		if err != nil || res.TotalMatching != tc.want {
			t.Errorf("%+v: %+v %v", tc.req, res, err)
		}
	}
	if res, _ := l.List(MistakeListRequest{Limit: 1}); res.Returned != 1 || res.Mistakes[0].Correct != "Виждам го" {
		t.Errorf("newest first: %+v", res)
	}
	if _, err := l.Delete(a.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := l.Delete(a.ID); err == nil {
		t.Error("deleting twice must fail")
	}
	wantTerms(t, quizPhrases(t, l), "Виждам го")
}

// A client may repeat a delete or review with the id of a mistake that is gone.
// That must fail and not reach a mistake logged since, even after a restart.
func TestDeletedMistakeIDIsNotReused(t *testing.T) {
	for name, reopen := range map[string]func(*MistakeLog) *MistakeLog{
		"same process":  func(l *MistakeLog) *MistakeLog { return l },
		"after restart": func(l *MistakeLog) *MistakeLog { return &MistakeLog{Path: l.Path, now: l.now} },
	} {
		t.Run(name, func(t *testing.T) {
			l, _ := mistakeLog(t)
			a := logMistake(t, l, MistakeRequest{Said: "x", Correct: "A"}).Mistake
			if _, err := l.Delete(a.ID); err != nil {
				t.Fatal(err)
			}
			l = reopen(l)
			logMistake(t, l, MistakeRequest{Said: "y", Correct: "B"})
			l = reopen(l)
			if m, err := l.Review(a.ID, ReviewMissed); err == nil {
				t.Errorf("stale id %d reviewed %q", a.ID, m.Correct)
			}
			if m, err := l.Delete(a.ID); err == nil {
				t.Errorf("stale id %d deleted %q", a.ID, m.Correct)
			}
			wantTerms(t, quizPhrases(t, l), "B")
		})
	}
}

// Logs from before last_id must not lose the highest id when its mistake is deleted.
func TestDeletedMistakeIDIsNotReusedInOldLog(t *testing.T) {
	l, _ := mistakeLog(t)
	l.Path = filepath.Join(t.TempDir(), "old.json")
	old := `{"format_version": 1, "items": [{"id": 2, "correct": "A", "said": ["x"]}, {"id": 3, "correct": "B", "said": ["y"]}]}`
	if err := os.WriteFile(l.Path, []byte(old), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := l.Delete(3); err != nil {
		t.Fatal(err)
	}
	if m := logMistake(t, l, MistakeRequest{Said: "z", Correct: "C"}).Mistake; m.ID != 4 {
		t.Errorf("new mistake got id %d, want 4", m.ID)
	}
}

func TestMistakeErrors(t *testing.T) {
	l, _ := mistakeLog(t)
	for _, req := range []MistakeRequest{
		{Said: "", Correct: "да"}, {Said: "не", Correct: " . "}, {Said: "Да.", Correct: "да"},
		{Said: "а", Correct: "б", Category: "spelling"},
	} {
		if _, err := l.Log(req); err == nil {
			t.Errorf("no error for %+v", req)
		}
	}
	// A mispronounced phrase is written like the right one.
	logMistake(t, l, MistakeRequest{Said: "въпрос", Correct: "въпрос", Category: "pronunciation"})
	if _, err := l.Review(1, "easy"); err == nil {
		t.Error("unknown result accepted")
	}
	if _, err := l.Review(9, ReviewRecalled); err == nil {
		t.Error("unknown id accepted")
	}
}

// A damaged log must be reported, not replaced by an empty one.
func TestDamagedMistakeLogIsKept(t *testing.T) {
	l, _ := mistakeLog(t)
	logMistake(t, l, MistakeRequest{Said: "а", Correct: "б"})
	if err := os.WriteFile(l.Path, []byte("{broken"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := l.Log(MistakeRequest{Said: "в", Correct: "г"}); err == nil {
		t.Error("damaged log accepted")
	}
	if data, _ := os.ReadFile(l.Path); string(data) != "{broken" {
		t.Errorf("damaged log overwritten: %s", data)
	}
}
