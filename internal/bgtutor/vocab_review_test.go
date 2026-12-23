package bgtutor

import (
	"path/filepath"
	"testing"
	"time"
)

func reviewNotebook(t *testing.T, terms ...string) (*Notebook, *time.Time) {
	t.Helper()
	clock := time.Date(2026, 12, 23, 18, 0, 0, 0, time.UTC)
	nb := NewNotebook(filepath.Join(t.TempDir(), "saved.json"), nil)
	nb.now = func() time.Time { return clock }
	for _, term := range terms {
		if _, err := nb.Save(SaveRequest{Term: term}); err != nil {
			t.Fatal(err)
		}
		clock = clock.Add(time.Minute)
	}
	return nb, &clock
}

func review(t *testing.T, nb *Notebook, term, result string) *VocabItem {
	t.Helper()
	it, err := nb.Review(ReviewRequest{Term: term, Result: result})
	if err != nil {
		t.Fatal(err)
	}
	return it
}

func drillTerms(t *testing.T, nb *Notebook, req DrillRequest) []string {
	t.Helper()
	res, err := nb.Drill(req)
	if err != nil {
		t.Fatal(err)
	}
	terms := []string{}
	for _, it := range res.Items {
		terms = append(terms, it.Term)
	}
	return terms
}

func wantTerms(t *testing.T, got []string, want ...string) {
	t.Helper()
	if len(got) != len(want) {
		t.Fatalf("got %v, want %v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatalf("got %v, want %v", got, want)
		}
	}
}

func TestDrillBringsMissedTermsBackFirst(t *testing.T) {
	nb, clock := reviewNotebook(t, "печиво", "покана", "според")
	wantTerms(t, drillTerms(t, nb, DrillRequest{}), "печиво", "покана", "според")

	// A miss goes to the back of the queue but stays in this session.
	review(t, nb, "печиво", ReviewMissed)
	wantTerms(t, drillTerms(t, nb, DrillRequest{}), "покана", "според", "печиво")

	review(t, nb, "покана", ReviewHinted)
	review(t, nb, "според", ReviewRecalled)
	wantTerms(t, drillTerms(t, nb, DrillRequest{}), "печиво")
	review(t, nb, "печиво", ReviewRecalled)
	wantTerms(t, drillTerms(t, nb, DrillRequest{}))
	if got := drillTerms(t, nb, DrillRequest{IncludeNotDue: true}); len(got) != 3 {
		t.Errorf("extra practice: %v", got)
	}

	// An hour earlier the next day everything is due again.
	*clock = clock.Add(23 * time.Hour)
	if got := drillTerms(t, nb, DrillRequest{Limit: 2}); len(got) != 2 {
		t.Errorf("next day: %v", got)
	}
}

func TestReviewSpacing(t *testing.T) {
	nb, clock := reviewNotebook(t, "смятам")
	for i, days := range []int{1, 3, 7, 14, 30, 60, 60} {
		it := review(t, nb, "Смятам", ReviewRecalled)
		want := clock.AddDate(0, 0, days).Add(-reviewSlack).Format(time.RFC3339)
		if it.Review.DueAt != want {
			t.Fatalf("recall %d: due %s, want %s", i+1, it.Review.DueAt, want)
		}
		// Recalling it again right away must not postpone it further.
		if again := review(t, nb, "смятам", ReviewRecalled); again.Review.DueAt != want {
			t.Fatalf("early recall moved the due date to %s", again.Review.DueAt)
		}
		*clock = clock.AddDate(0, 0, days)
	}
	if it := review(t, nb, "смятам", ReviewHinted); it.Review.Step != 1 {
		t.Errorf("hinted: step %d", it.Review.Step)
	}
	if it := review(t, nb, "смятам", ReviewMissed); it.Review.Step != 0 || it.Review.Misses != 1 {
		t.Errorf("missed: %+v", it.Review)
	}
}

func TestSavingAgainMakesTermDue(t *testing.T) {
	nb, _ := reviewNotebook(t, "покана")
	review(t, nb, "покана", ReviewRecalled)
	wantTerms(t, drillTerms(t, nb, DrillRequest{}))
	if _, err := nb.Save(SaveRequest{Term: "покана"}); err != nil {
		t.Fatal(err)
	}
	wantTerms(t, drillTerms(t, nb, DrillRequest{}), "покана")
}

func TestReviewErrors(t *testing.T) {
	nb, _ := reviewNotebook(t, "си")
	if _, err := nb.Save(SaveRequest{Term: "си", Kind: "rule"}); err != nil {
		t.Fatal(err)
	}
	for _, req := range []ReviewRequest{
		{Term: "няма", Result: ReviewRecalled},
		{Term: "си", Result: ReviewRecalled}, // saved under two kinds
		{Term: "си", Kind: "rule", Result: "easy"},
		{Term: "си", Kind: "verb", Result: ReviewMissed},
	} {
		if _, err := nb.Review(req); err == nil {
			t.Errorf("no error for %+v", req)
		}
	}
	if _, err := nb.Review(ReviewRequest{Term: "си", Kind: "rule", Result: ReviewMissed}); err != nil {
		t.Error(err)
	}
}
