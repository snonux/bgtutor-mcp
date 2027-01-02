package bgtutor

import (
	"slices"
	"strings"
	"time"
	"unicode/utf8"
)

type TalkFeedback struct {
	SessionID     string `json:"session_id" jsonschema:"current conversation id"`
	Confidence    string `json:"confidence" jsonschema:"observed fluency: support, steady or strong"`
	Comprehension string `json:"comprehension" jsonschema:"understanding: support, steady or strong"`
	Feedback      string `json:"feedback" jsonschema:"brief Bulgarian feedback and next goal, no personal details or verbatim answers, maximum 360 characters"`
}

type TalkResult struct {
	Assessment TalkFeedback `json:"assessment"`
	Options    TalkOptions  `json:"options"`
	Turns      int          `json:"turns"`
	Finished   int64        `json:"finished_ms"`
	Focus      string       `json:"focus"`
}

type TalkStats struct {
	StudySummary
	Completed map[string]int `json:"completed"`
	Sessions  int            `json:"sessions"`
	Suggested string         `json:"suggested_level"`
	Focus     string         `json:"focus,omitempty"`
	Recent    []TalkResult   `json:"recent"`
}

func (f *studyFile) finished(t *TalkSession) bool {
	if t == nil {
		return false
	}
	return slices.ContainsFunc(f.Results, func(r TalkResult) bool { return r.Assessment.SessionID == t.ID })
}

func (s *StudyStore) TalkStats() (TalkStats, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	f, err := s.read()
	if err != nil {
		return TalkStats{}, err
	}
	return f.stats(), nil
}

func (f *studyFile) stats() TalkStats {
	out := TalkStats{StudySummary: *f.summary(time.Now()), Completed: map[string]int{}, Sessions: len(f.Results), Suggested: "A2", Recent: []TalkResult{}}
	for _, r := range f.Results {
		out.Completed[r.Options.Scenario]++
	}
	if len(f.Results) == 0 {
		return out
	}
	out.Recent = append(out.Recent, f.Results[max(0, len(f.Results)-5):]...)
	slices.Reverse(out.Recent)
	last := out.Recent[0]
	level := slices.Index(levels, last.Options.Level)
	if level < 0 {
		return out
	}
	if last.Assessment.Confidence == "support" || last.Assessment.Comprehension == "support" {
		level = max(0, level-1)
		out.Focus = last.Focus
	} else if len(out.Recent) > 1 && strong(last) && strong(out.Recent[1]) && last.Options.Level == out.Recent[1].Options.Level {
		level = min(level+1, len(levels)-1)
	}
	out.Suggested = levels[level]
	return out
}

func strong(r TalkResult) bool {
	return r.Turns >= 3 && r.Assessment.Confidence == "strong" && r.Assessment.Comprehension == "strong"
}

// A completed conversation cannot be reopened by a delayed autosave.
func (s *StudyStore) Finish(in TalkFeedback, scenes []Scenario) (TalkStats, error) {
	choices := []string{"support", "steady", "strong"}
	if !s.Conversation || !slices.Contains(choices, in.Confidence) || !slices.Contains(choices, in.Comprehension) || strings.TrimSpace(in.Feedback) == "" || utf8.RuneCountInString(in.Feedback) > 360 {
		return TalkStats{}, userErrorf("Invalid conversation feedback.")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	f, err := s.read()
	if err != nil {
		return TalkStats{}, err
	}
	if f.finished(&TalkSession{ID: in.SessionID}) {
		return f.stats(), nil
	}
	if f.Resume == nil || f.Resume.Talk == nil || f.Resume.Talk.ID != in.SessionID || f.Resume.Turns == 0 {
		return TalkStats{}, userErrorf("Save at least one reply to the current conversation first.")
	}
	opts := f.Resume.Talk.Options
	scene, err := FindScenario(scenes, opts.Scenario)
	if err != nil {
		return TalkStats{}, err
	}
	result := TalkResult{in, opts, f.Resume.Turns, time.Now().UnixMilli(), scene.Focus}
	f.Results = append(f.Results, result)
	f.Resume = nil
	if err = writeJSONAtomic(s.Path, f, 0600); err != nil {
		return TalkStats{}, err
	}
	return f.stats(), nil
}
