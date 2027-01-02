package bgtutor

import (
	"fmt"
	"sync"
	"time"
	"unicode/utf8"
)

// StudyCheckpoint is a resume point, independent of assessed mastery.
// Keep only the last visible tutor prompt, never a learner's raw answers.
type StudyCheckpoint struct {
	Talk       *TalkSession `json:"talk,omitempty"`
	MaterialID string       `json:"material_id"`
	Index      int          `json:"index"`
	Status     string       `json:"status"`
	Prompt     string       `json:"prompt,omitempty"`
	Turns      int          `json:"turns"`
	UpdatedMS  int64        `json:"updated_ms"`
}

type StudySnapshot struct {
	Device  string           `json:"device,omitempty"`
	Seconds map[string]int   `json:"seconds,omitempty"`
	Resume  *StudyCheckpoint `json:"resume,omitempty"`
}

type StudySummary struct {
	Seconds map[string]int   `json:"seconds"`
	Resume  *StudyCheckpoint `json:"resume,omitempty"`
}

type studyFile struct {
	Results []TalkResult              `json:"results,omitempty"`
	Version int                       `json:"version"`
	Devices map[string]map[string]int `json:"devices"`
	Resume  *StudyCheckpoint          `json:"resume,omitempty"`
}

type StudyStore struct {
	Conversation bool
	Path         string
	mu           sync.Mutex
}

func (s *StudyStore) valid(c *StudyCheckpoint) bool {
	if c == nil {
		return true
	}
	if s.Conversation != (c.Talk != nil) {
		return false
	}
	if c.Talk != nil && (!c.Talk.valid() || c.MaterialID != "talk/"+c.Talk.Options.Scenario || c.Index != 0) {
		return false
	}
	if c.MaterialID == "" || len(c.MaterialID) > 512 || c.Index < 0 || c.Index > 100000 || c.Turns < 0 || c.UpdatedMS <= 0 || utf8.RuneCountInString(c.Prompt) > 360 {
		return false
	}
	switch c.Status {
	case "in_progress", "awaiting_answer", "answered", "paused":
		return true
	}
	return false
}

func validStudyDays(days map[string]int) bool {
	for key, seconds := range days {
		if _, err := time.Parse(time.DateOnly, key); err != nil || seconds < 0 || seconds > 90000 {
			return false
		}
	}
	return true
}

func (s *StudyStore) read() (*studyFile, error) {
	f := &studyFile{Version: 1, Devices: map[string]map[string]int{}}
	if err := readJSONIfExists(s.Path, f, "study history"); err != nil {
		return nil, err
	}
	if f.Version != 1 || f.Devices == nil || !s.valid(f.Resume) {
		return nil, fmt.Errorf("invalid study history")
	}
	for id, days := range f.Devices {
		if !installationID.MatchString(id) || days == nil || !validStudyDays(days) {
			return nil, fmt.Errorf("invalid study history entry")
		}
	}
	return f, nil
}

// Sync accepts cumulative local counters, so repeated or out-of-order uploads
// cannot inflate time. Empty input reads the combined history without writing.
func (s *StudyStore) Sync(in StudySnapshot, now time.Time) (*StudySummary, error) {
	if (in.Device != "" || len(in.Seconds) > 0 || in.Resume != nil) && !installationID.MatchString(in.Device) {
		return nil, userErrorf("Invalid installation ID.")
	}
	if len(in.Seconds) > 370 || !validStudyDays(in.Seconds) || !s.valid(in.Resume) ||
		(in.Resume != nil && in.Resume.UpdatedMS > now.Add(5*time.Minute).UnixMilli()) {
		return nil, userErrorf("Invalid study counters or checkpoint.")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	f, err := s.read()
	if err != nil {
		return nil, err
	}
	if f.merge(in) {
		if len(f.Devices) > 128 {
			return nil, fmt.Errorf("study history device limit reached")
		}
		if err := writeJSONAtomic(s.Path, f, 0600); err != nil {
			return nil, err
		}
	}
	return f.summary(now), nil
}

func (f *studyFile) merge(in StudySnapshot) bool {
	changed := false
	for day, seconds := range in.Seconds {
		if seconds <= f.Devices[in.Device][day] {
			continue
		}
		if f.Devices[in.Device] == nil {
			f.Devices[in.Device] = map[string]int{}
		}
		f.Devices[in.Device][day] = seconds
		changed = true
	}
	if in.Resume != nil && !f.finished(in.Resume.Talk) && (f.Resume == nil || in.Resume.UpdatedMS > f.Resume.UpdatedMS) {
		f.Resume = in.Resume
		changed = true
	}
	return changed
}

// Retain history on disk and bound the response to the last year.
func (f *studyFile) summary(now time.Time) *StudySummary {
	out := &StudySummary{Seconds: map[string]int{}, Resume: f.Resume}
	from := now.UTC().AddDate(0, 0, -366).Format(time.DateOnly)
	for _, days := range f.Devices {
		for day, n := range days {
			if day >= from {
				out.Seconds[day] += n
			}
		}
	}
	return out
}
