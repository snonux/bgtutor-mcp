package bgtutor

import (
	"sort"
	"strings"
	"time"
)

// Outcomes of asking the learner for one saved term or logged mistake.
const (
	ReviewRecalled = "recalled" // right without help
	ReviewHinted   = "hinted"   // right after a hint
	ReviewMissed   = "missed"   // the tutor had to say it
)

// reviewDays is the wait after each recall in a row. A term climbs one step per
// unaided recall, stays on the last step, and falls back when it needs help.
var reviewDays = []int{1, 3, 7, 14, 30, 60}

// reviewSlack makes a term due a little early, so that practising at a slightly
// earlier hour the next day still finds yesterday's words.
const reviewSlack = 4 * time.Hour

// ReviewState is the spaced-repetition state of one term or mistake. It is absent
// until the first review; such an item has been due since it was saved.
type ReviewState struct {
	Step           int    `json:"step"` // recalls in a row, capped at len(reviewDays)
	DueAt          string `json:"due_at"`
	LastResult     string `json:"last_result"`
	LastReviewedAt string `json:"last_reviewed_at"`
	Reviews        int    `json:"reviews"`
	Misses         int    `json:"misses"`
}

// ReviewRequest is the input of record_vocabulary_review. An empty Kind works
// when the term is saved under one kind only.
type ReviewRequest struct {
	Term   string
	Kind   string
	Result string
}

// DrillRequest is the input of get_vocabulary_drill and get_mistake_quiz.
// IncludeNotDue adds items that are not due yet, for a learner who wants extra practice.
type DrillRequest struct {
	Limit         int
	IncludeNotDue bool
}

// DrillResult is the output of get_vocabulary_drill, longest overdue first.
type DrillResult struct {
	DueCount   int         `json:"due_count"`
	TotalSaved int         `json:"total_saved"`
	NextDueAt  string      `json:"next_due_at,omitempty"` // earliest term not due yet
	Items      []VocabItem `json:"items"`
}

// Drill picks the terms to practise now.
func (n *Notebook) Drill(req DrillRequest) (*DrillResult, error) {
	n.mu.Lock()
	f, err := n.read()
	n.mu.Unlock()
	if err != nil {
		return nil, err
	}
	q := pickDue(f.Items, (*VocabItem).dueAt, req, n.now())
	return &DrillResult{DueCount: q.dueCount, TotalSaved: len(f.Items), NextDueAt: q.nextDueAt, Items: q.items}, nil
}

type dueQueue[T any] struct {
	items     []T
	dueCount  int
	nextDueAt string // earliest item not due yet, if any
}

// pickDue returns what to practise now, longest overdue first. Missed items are
// due again at once but queue behind the others, so they return later in the
// same session. It sorts all in place.
func pickDue[T any](all []T, dueAt func(*T) string, req DrillRequest, at time.Time) dueQueue[T] {
	now := at.UTC().Format(time.RFC3339)
	sort.SliceStable(all, func(i, j int) bool { return dueAt(&all[i]) < dueAt(&all[j]) })
	q := dueQueue[T]{items: []T{}}
	q.dueCount = sort.Search(len(all), func(i int) bool { return dueAt(&all[i]) > now })
	if q.dueCount < len(all) {
		q.nextDueAt = dueAt(&all[q.dueCount])
	}
	if !req.IncludeNotDue {
		all = all[:q.dueCount]
	}
	limit := req.Limit
	if limit <= 0 {
		limit = 10
	}
	q.items = append(q.items, all[:min(limit, 50, len(all))]...)
	return q
}

// Review records how the learner did on one term and schedules the next time.
func (n *Notebook) Review(req ReviewRequest) (*VocabItem, error) {
	req.Term = strings.TrimSpace(req.Term)
	req.Kind = normalizeKind(req.Kind)
	if req.Kind != "" && !validKind(req.Kind) {
		return nil, userErrorf("kind must be one of %s.", strings.Join(VocabKinds, ", "))
	}
	result, err := normalizeResult(req.Result)
	if err != nil {
		return nil, err
	}
	n.mu.Lock()
	defer n.mu.Unlock()
	f, err := n.read()
	if err != nil {
		return nil, err
	}
	i, err := findForReview(f.Items, req.Term, req.Kind)
	if err != nil {
		return nil, err
	}
	it := &f.Items[i]
	it.Review = it.Review.next(it.dueAt(), result, n.now())
	return it, n.write(f)
}

func normalizeResult(result string) (string, error) {
	result = strings.ToLower(strings.TrimSpace(result))
	if result != ReviewRecalled && result != ReviewHinted && result != ReviewMissed {
		return "", userErrorf("result must be recalled, hinted or missed.")
	}
	return result, nil
}

func findForReview(items []VocabItem, term, kind string) (int, error) {
	found := -1
	for i, it := range items {
		if !strings.EqualFold(it.Term, term) || (kind != "" && it.Kind != kind) {
			continue
		}
		if found >= 0 {
			return -1, userErrorf("%q is saved under more than one kind. Pass kind too.", term)
		}
		found = i
	}
	if found < 0 {
		return -1, userErrorf("%q is not in the notebook. Use a term from get_vocabulary_drill.", term)
	}
	return found, nil
}

// dueAt returns an RFC 3339 UTC time; those compare correctly as strings.
func (it *VocabItem) dueAt() string {
	if it.Review == nil {
		return it.SavedAt
	}
	return it.Review.DueAt
}

// A persisted step must be safe to advance into the interval table.
func (r *ReviewState) validStep() bool {
	return r == nil || (r.Step >= 0 && r.Step <= len(reviewDays))
}

// next returns the state after one more review of an item that was due at dueAt.
// It works on a nil state, which is an item's first review.
func (r *ReviewState) next(dueAt, result string, at time.Time) *ReviewState {
	now := at.UTC()
	stamp := now.Format(time.RFC3339)
	early := dueAt > stamp
	if r == nil {
		r = &ReviewState{}
	}
	r.Reviews++
	r.LastResult, r.LastReviewedAt = result, stamp
	switch {
	case result == ReviewMissed:
		r.Misses++
		r.restart(stamp)
		return r
	case result == ReviewHinted:
		r.Step = 1
	case early:
		// Extra practice shortly after the last review says little about
		// long-term memory, so it must not push the item further away.
		return r
	default:
		r.Step = min(r.Step+1, len(reviewDays))
	}
	r.DueAt = now.AddDate(0, 0, reviewDays[r.Step-1]).Add(-reviewSlack).Format(time.RFC3339)
	return r
}

// restart makes an item due now and begins its climb again.
func (r *ReviewState) restart(stamp string) { r.Step, r.DueAt = 0, stamp }
