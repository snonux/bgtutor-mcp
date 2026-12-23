package bgtutor

import (
	"sort"
	"strings"
	"time"
)

// Outcomes of asking the learner for one saved term.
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

// VocabReview is the spaced-repetition state of one item. It is absent until
// the first review; such an item has been due since it was saved.
type VocabReview struct {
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

// DrillRequest is the input of get_vocabulary_drill. IncludeNotDue adds terms
// that are not due yet, for a learner who wants extra practice.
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

// Drill picks the terms to practise now. Missed terms are due again at once but
// queue behind the others, so they return later in the same session.
func (n *Notebook) Drill(req DrillRequest) (*DrillResult, error) {
	n.mu.Lock()
	f, err := n.read()
	n.mu.Unlock()
	if err != nil {
		return nil, err
	}
	now := n.now().UTC().Format(time.RFC3339)
	items := f.Items
	sort.SliceStable(items, func(i, j int) bool { return items[i].dueAt() < items[j].dueAt() })
	res := &DrillResult{TotalSaved: len(items), Items: []VocabItem{}}
	res.DueCount = sort.Search(len(items), func(i int) bool { return items[i].dueAt() > now })
	if res.DueCount < len(items) {
		res.NextDueAt = items[res.DueCount].dueAt()
	}
	if !req.IncludeNotDue {
		items = items[:res.DueCount]
	}
	limit := req.Limit
	if limit <= 0 {
		limit = 10
	}
	res.Items = append(res.Items, items[:min(limit, 50, len(items))]...)
	return res, nil
}

// Review records how the learner did on one term and schedules the next time.
func (n *Notebook) Review(req ReviewRequest) (*VocabItem, error) {
	req.Term = strings.TrimSpace(req.Term)
	req.Kind = normalizeKind(req.Kind)
	req.Result = strings.ToLower(strings.TrimSpace(req.Result))
	switch {
	case req.Kind != "" && !validKind(req.Kind):
		return nil, userErrorf("kind must be one of %s.", strings.Join(VocabKinds, ", "))
	case req.Result != ReviewRecalled && req.Result != ReviewHinted && req.Result != ReviewMissed:
		return nil, userErrorf("result must be recalled, hinted or missed.")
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
	f.Items[i].schedule(req.Result, n.now().UTC())
	return &f.Items[i], n.write(f)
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

func (it *VocabItem) schedule(result string, now time.Time) {
	stamp := now.Format(time.RFC3339)
	early := it.dueAt() > stamp
	if it.Review == nil {
		it.Review = &VocabReview{}
	}
	r := it.Review
	r.Reviews++
	r.LastResult, r.LastReviewedAt = result, stamp
	switch {
	case result == ReviewMissed:
		r.Misses++
		r.Step, r.DueAt = 0, stamp
		return
	case result == ReviewHinted:
		r.Step = 1
	case early:
		// Extra practice shortly after the last review says little about
		// long-term memory, so it must not push the term further away.
		return
	default:
		r.Step = min(r.Step+1, len(reviewDays))
	}
	r.DueAt = now.AddDate(0, 0, reviewDays[r.Step-1]).Add(-reviewSlack).Format(time.RFC3339)
}
