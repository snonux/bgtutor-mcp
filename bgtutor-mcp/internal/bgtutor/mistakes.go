package bgtutor

import (
	"fmt"
	"sort"
	"strings"
	"sync"
	"time"
	"unicode"
)

// MistakeCategories lists the kinds of mistake that can be logged.
var MistakeCategories = []string{"grammar", "word_choice", "word_order", "pronunciation", "other"}

// Mistake is one entry in vocabulary/mistakes.json. Correct identifies it:
// different wrong attempts at the same phrase collect in Said.
type Mistake struct {
	ID        int      `json:"id"`
	Correct   string   `json:"correct"`
	Said      []string `json:"said"`
	Meaning   string   `json:"meaning,omitempty"`
	Category  string   `json:"category"`
	Rule      string   `json:"rule,omitempty"`
	TimesMade int      `json:"times_made"`
	LoggedAt  string   `json:"logged_at"`
	LastMade  string   `json:"last_made_at"`

	Review *ReviewState `json:"review,omitempty"`
}

// mistakeFile is the content of vocabulary/mistakes.json. LastID is the highest
// id given out so far. The items alone cannot tell, because the mistake that had
// it may be deleted, and giving its id to a new mistake would let a repeated
// delete or review of the old one hit the new one.
type mistakeFile struct {
	FormatVersion int       `json:"format_version"`
	LastID        int       `json:"last_id"`
	Items         []Mistake `json:"items"`
}

// MistakeRequest is the input of log_mistake.
type MistakeRequest struct {
	Said     string
	Correct  string
	Meaning  string
	Category string
	Rule     string
}

// MistakeResult reports whether the mistake is new ("logged") or was made
// before ("made_again"), plus the stored entry.
type MistakeResult struct {
	Status  string  `json:"status"`
	Mistake Mistake `json:"mistake"`
}

// MistakeListRequest is the input of list_mistakes; zero values mean "no filter".
type MistakeListRequest struct {
	Query    string
	Category string
	Limit    int
}

// MistakeList is the output of list_mistakes.
type MistakeList struct {
	TotalMatching int       `json:"total_matching"`
	Returned      int       `json:"returned"`
	Mistakes      []Mistake `json:"mistakes"`
}

// MistakeQuiz is the output of get_mistake_quiz, longest overdue first.
type MistakeQuiz struct {
	DueCount    int       `json:"due_count"`
	TotalLogged int       `json:"total_logged"`
	NextDueAt   string    `json:"next_due_at,omitempty"` // earliest mistake not due yet
	Mistakes    []Mistake `json:"mistakes"`
}

// MistakeLog keeps what the learner said wrong, for later quizzes. Like the
// Notebook it is one JSON file with this process as its only writer.
type MistakeLog struct {
	Path string
	now  func() time.Time
	mu   sync.Mutex
}

// NewMistakeLog returns a log stored at path.
func NewMistakeLog(path string) *MistakeLog {
	return &MistakeLog{Path: path, now: time.Now}
}

// Log adds a mistake. Making a known one again counts it and makes it due at
// once, instead of adding a duplicate.
func (l *MistakeLog) Log(req MistakeRequest) (*MistakeResult, error) {
	req, err := cleanMistake(req)
	if err != nil {
		return nil, err
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	f, err := l.read()
	if err != nil {
		return nil, err
	}
	stamp := l.now().UTC().Format(time.RFC3339)
	for i := range f.Items {
		if samePhrase(f.Items[i].Correct, req.Correct) {
			f.Items[i].madeAgain(req, stamp)
			return &MistakeResult{Status: "made_again", Mistake: f.Items[i]}, l.write(f)
		}
	}
	f.LastID++
	m := Mistake{
		ID: f.LastID, Correct: req.Correct, Said: []string{req.Said}, Meaning: req.Meaning,
		Category: req.Category, Rule: req.Rule, TimesMade: 1, LoggedAt: stamp, LastMade: stamp,
	}
	if m.Category == "" {
		m.Category = "other"
	}
	f.Items = append(f.Items, m)
	return &MistakeResult{Status: "logged", Mistake: m}, l.write(f)
}

// List returns matching mistakes, most recently made first.
func (l *MistakeLog) List(req MistakeListRequest) (*MistakeList, error) {
	req.Category = normalizeCategory(req.Category)
	if err := checkCategory(req.Category); err != nil {
		return nil, err
	}
	l.mu.Lock()
	f, err := l.read()
	l.mu.Unlock()
	if err != nil {
		return nil, err
	}
	query := strings.ToLower(strings.TrimSpace(req.Query))
	matches := []Mistake{}
	for _, m := range f.Items {
		if (req.Category == "" || m.Category == req.Category) && m.contains(query) {
			matches = append(matches, m)
		}
	}
	// Times have one-second resolution, so break ties by id (higher = newer).
	sort.Slice(matches, func(i, j int) bool {
		if matches[i].LastMade != matches[j].LastMade {
			return matches[i].LastMade > matches[j].LastMade
		}
		return matches[i].ID > matches[j].ID
	})
	limit := req.Limit
	if limit <= 0 {
		limit = 50
	}
	limit = min(limit, 500, len(matches))
	return &MistakeList{TotalMatching: len(matches), Returned: limit, Mistakes: matches[:limit]}, nil
}

// Quiz picks the mistakes to practise now, on the same schedule as vocabulary.
func (l *MistakeLog) Quiz(req DrillRequest) (*MistakeQuiz, error) {
	l.mu.Lock()
	f, err := l.read()
	l.mu.Unlock()
	if err != nil {
		return nil, err
	}
	q := pickDue(f.Items, (*Mistake).dueAt, req, l.now())
	return &MistakeQuiz{DueCount: q.dueCount, TotalLogged: len(f.Items), NextDueAt: q.nextDueAt, Mistakes: q.items}, nil
}

// Review records how the learner did on one mistake and schedules the next time.
func (l *MistakeLog) Review(id int, result string) (*Mistake, error) {
	result, err := normalizeResult(result)
	if err != nil {
		return nil, err
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	f, i, err := l.find(id)
	if err != nil {
		return nil, err
	}
	m := &f.Items[i]
	m.Review = m.Review.next(m.dueAt(), result, l.now())
	return m, l.write(f)
}

// Delete removes one mistake and returns it.
func (l *MistakeLog) Delete(id int) (*Mistake, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	f, i, err := l.find(id)
	if err != nil {
		return nil, err
	}
	m := f.Items[i]
	f.Items = append(f.Items[:i], f.Items[i+1:]...)
	return &m, l.write(f)
}

func (l *MistakeLog) find(id int) (*mistakeFile, int, error) {
	f, err := l.read()
	if err != nil {
		return nil, 0, err
	}
	for i := range f.Items {
		if f.Items[i].ID == id {
			return f, i, nil
		}
	}
	return nil, 0, userErrorf("There is no mistake with id %d. Use an id from get_mistake_quiz or list_mistakes.", id)
}

func (l *MistakeLog) read() (*mistakeFile, error) {
	f := &mistakeFile{FormatVersion: FormatVersion, Items: []Mistake{}}
	if err := readJSONIfExists(l.Path, f, "mistake log"); err != nil {
		return nil, err
	}
	if f.FormatVersion != FormatVersion || f.Items == nil {
		return nil, fmt.Errorf("invalid or unsupported mistake log")
	}
	// A log from before last_id only has its items to go by. Catching up on every
	// read means that Delete also stores the id it is about to remove.
	for i := range f.Items {
		item := f.Items[i]
		if item.ID < 1 || item.Correct == "" || !item.Review.validStep() {
			return nil, fmt.Errorf("invalid mistake %d", item.ID)
		}
		f.LastID = max(f.LastID, item.ID)
	}
	return f, nil
}

func (l *MistakeLog) write(f *mistakeFile) error { return WriteJSONAtomic(l.Path, f) }

func (m *Mistake) dueAt() string {
	if m.Review == nil {
		return m.LoggedAt
	}
	return m.Review.DueAt
}

func (m *Mistake) madeAgain(req MistakeRequest, stamp string) {
	m.TimesMade++
	m.LastMade = stamp
	if m.Review != nil {
		m.Review.restart(stamp)
	}
	known := false
	for _, said := range m.Said {
		known = known || samePhrase(said, req.Said)
	}
	if !known {
		m.Said = append(m.Said, req.Said)
	}
	// The latest explanation wins: it fits the attempt the learner remembers.
	if req.Meaning != "" {
		m.Meaning = req.Meaning
	}
	if req.Rule != "" {
		m.Rule = req.Rule
	}
	if req.Category != "" {
		m.Category = req.Category
	}
}

func (m *Mistake) contains(query string) bool {
	fields := append([]string{m.Correct, m.Meaning, m.Rule}, m.Said...)
	for _, field := range fields {
		if strings.Contains(strings.ToLower(field), query) {
			return true
		}
	}
	return false
}

func cleanMistake(req MistakeRequest) (MistakeRequest, error) {
	req.Category = normalizeCategory(req.Category)
	for _, field := range []*string{&req.Said, &req.Correct, &req.Meaning, &req.Rule} {
		*field = strings.TrimSpace(*field)
		if len([]rune(*field)) > 500 {
			return req, userErrorf("Each field may have at most 500 characters. Log only the phrase with the mistake.")
		}
	}
	switch {
	case phraseKey(req.Said) == "" || phraseKey(req.Correct) == "":
		return req, userErrorf("said and correct must not be empty.")
	case req.Category != "pronunciation" && samePhrase(req.Said, req.Correct):
		// Written down, a mispronounced phrase looks the same as the right one.
		return req, userErrorf("said and correct are the same phrase, so there is no mistake to log.")
	}
	return req, checkCategory(req.Category)
}

// samePhrase ignores case, punctuation and spacing, which speech recognition
// writes differently each time.
func samePhrase(a, b string) bool { return phraseKey(a) == phraseKey(b) }

func phraseKey(s string) string {
	return strings.Join(strings.FieldsFunc(strings.ToLower(s), func(r rune) bool {
		return !unicode.IsLetter(r) && !unicode.IsDigit(r) && !unicode.IsMark(r)
	}), " ")
}

// normalizeCategory accepts "Word order" from the voice AI.
func normalizeCategory(category string) string {
	return strings.ReplaceAll(strings.ToLower(strings.TrimSpace(category)), " ", "_")
}

// checkCategory accepts an empty category, which means none was given.
func checkCategory(category string) error {
	if category == "" {
		return nil
	}
	for _, c := range MistakeCategories {
		if c == category {
			return nil
		}
	}
	return userErrorf("category must be one of %s.", strings.Join(MistakeCategories, ", "))
}
