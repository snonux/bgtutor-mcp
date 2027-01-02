package bgtutor

import (
	"crypto/rand"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"fmt"
	mathrand "math/rand/v2"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"unicode/utf8"
)

//go:embed conversations/scenarios.json
var builtInScenes []byte

type Scenario struct {
	ID          string `json:"id"`
	Category    string `json:"category"`
	Title       string `json:"title"`
	Role        string `json:"role"`
	Goal        string `json:"goal"`
	Opening     string `json:"opening"`
	Twist       string `json:"twist"`
	Alternative string `json:"alternative"`
	Focus       string `json:"focus"`
}

var freeTalk = Scenario{ID: "free", Category: "Free conversation", Title: "Свободен разговор", Role: "приятел", Goal: "Follow the learner's interests", Opening: "Как мина денят ти?", Twist: "Какво би променил?", Alternative: "А какво би направил един твой приятел?", Focus: "fluency"}

func LoadScenarios(dir string) ([]Scenario, error) {
	data, err := os.ReadFile(filepath.Join(dir, "conversations", "scenarios.json"))
	if os.IsNotExist(err) {
		data = builtInScenes
	} else if err != nil {
		return nil, err
	}
	var scenes []Scenario
	if err = json.Unmarshal(data, &scenes); err != nil {
		return nil, err
	}
	if len(scenes) == 0 {
		return nil, fmt.Errorf("empty scenario library")
	}
	seen := map[string]bool{"free": true, "surprise": true, "weak": true}
	for _, s := range scenes {
		if seen[s.ID] || !ValidEpisodeID(s.ID) {
			return nil, fmt.Errorf("invalid or duplicate scenario %q", s.ID)
		}
		seen[s.ID] = true
		for _, field := range []string{s.Title, s.Category, s.Role, s.Goal, s.Opening, s.Twist, s.Alternative, s.Focus} {
			if strings.TrimSpace(field) == "" {
				return nil, fmt.Errorf("incomplete scenario %q", s.ID)
			}
		}
	}
	return scenes, nil
}

type TalkOptions struct {
	Scenario    string `json:"scenario" jsonschema:"scenario ID or free, surprise, weak"`
	Style       string `json:"style,omitempty" jsonschema:"roleplay, free or guided"`
	Level       string `json:"level,omitempty" jsonschema:"auto or A1 to C2"`
	Corrections string `json:"corrections,omitempty" jsonschema:"natural, immersion, intensive or silent"`
	Topic       string `json:"topic,omitempty" jsonschema:"optional short practice topic, no personal details"`
}
type TalkSession struct {
	ID           string      `json:"id"`
	Options      TalkOptions `json:"options"`
	Complication int         `json:"complication"`
}

var levels = []string{"A1", "A2", "B1", "B2", "C1", "C2"}

func (o TalkOptions) valid() bool {
	return (o.Scenario == "free" || ValidEpisodeID(o.Scenario)) && slices.Contains(levels, o.Level) &&
		slices.Contains([]string{"roleplay", "free", "guided"}, o.Style) &&
		slices.Contains([]string{"natural", "immersion", "intensive", "silent"}, o.Corrections) && utf8.RuneCountInString(o.Topic) <= 100
}

func (s TalkSession) valid() bool {
	return installationID.MatchString(s.ID) && s.Options.valid() && s.Complication >= 0 && s.Complication <= 2
}

func (o TalkOptions) Start(scenes []Scenario, stats TalkStats) (TalkSession, error) {
	if o.Level == "" || o.Level == "auto" {
		o.Level = stats.Suggested
	}
	if o.Corrections == "" {
		o.Corrections = "natural"
	}
	if o.Style == "" {
		o.Style = "roleplay"
		if o.Scenario == "free" {
			o.Style = "free"
		}
	}
	if o.Scenario == "weak" || o.Scenario == "surprise" {
		if o.Scenario == "weak" {
			o.Style = "guided"
		}
		o.Scenario = pickScene(scenes, stats).ID
	}
	if !o.valid() {
		return TalkSession{}, userErrorf("Invalid conversation settings.")
	}
	var id [16]byte
	if _, err := rand.Read(id[:]); err != nil {
		return TalkSession{}, err
	}
	return TalkSession{ID: hex.EncodeToString(id[:]), Options: o}, nil
}

// Prefer unpractised scenarios and topics that needed support. Randomise
// within the best group to avoid a fixed sequence after every login.
func pickScene(scenes []Scenario, stats TalkStats) Scenario {
	var choices []Scenario
	best := -1
	for _, s := range scenes {
		score := 0
		if stats.Completed[s.ID] == 0 {
			score++
		}
		if stats.Focus == s.Focus {
			score += 2
		}
		if stats.Resume != nil && stats.Resume.Talk.Options.Scenario == s.ID {
			score -= 1
		}
		if score > best {
			choices = nil
			best = score
		}
		if score == best {
			choices = append(choices, s)
		}
	}
	return choices[mathrand.IntN(len(choices))]
}

func FindScenario(scenes []Scenario, id string) (Scenario, error) {
	if id == "free" {
		return freeTalk, nil
	}
	for _, scene := range scenes {
		if scene.ID == id {
			return scene, nil
		}
	}
	return Scenario{}, userErrorf("No such scenario.")
}
