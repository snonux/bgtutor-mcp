package bgtutor

import (
	"strings"
	"unicode/utf8"
)

// Languages an episode can be read aloud in.
const (
	ReadBulgarian = "bulgarian"
	ReadEnglish   = "english"
	ReadBoth      = "both"
)

// readPartRunes is the target length of one part, about a minute of speech.
// Voice apps tend to cut off longer turns.
const readPartRunes = 900

// ReadRequest is the input of read_episode. An empty Language means Bulgarian
// and StartIndex 0 means the first paragraph.
type ReadRequest struct {
	EpisodeID  string
	StartIndex int
	Language   string
}

// ReadLine is one paragraph to say aloud. Only the requested languages are set.
type ReadLine struct {
	Index     int    `json:"index"`
	Speaker   string `json:"speaker"`
	Bulgarian string `json:"bulgarian,omitempty"`
	English   string `json:"english,omitempty"`
}

// ReadPart is what read_episode returns: consecutive whole paragraphs without
// teaching notes, and where to continue.
type ReadPart struct {
	EpisodeID       string     `json:"episode_id"`
	EpisodeTitle    string     `json:"episode_title"`
	Language        string     `json:"language"`
	Lines           []ReadLine `json:"lines"`
	TotalParagraphs int        `json:"total_paragraphs"`
	IsLast          bool       `json:"is_last"`
	NextIndex       *int       `json:"next_index"`
}

// ReadAloud returns the next part of an episode for reading straight through.
// It always holds at least one paragraph, however long that is.
func (l *Library) ReadAloud(req ReadRequest) (*ReadPart, error) {
	language := strings.ToLower(strings.TrimSpace(req.Language))
	switch language {
	case "":
		language = ReadBulgarian
	case ReadBulgarian, ReadEnglish, ReadBoth:
	default:
		return nil, userErrorf("language must be bulgarian, english or both.")
	}
	ep, err := l.Episode(req.EpisodeID)
	if err != nil {
		return nil, err
	}
	if !ep.Ready() {
		return nil, userErrorf("Episode %q is not ready to play: %s", req.EpisodeID, ep.Problem)
	}
	start, total := req.StartIndex, len(ep.Paragraphs)
	if start == 0 {
		start = 1
	}
	if start < 1 || start > total {
		return nil, userErrorf("Paragraph index %d is out of range for %q. Valid indexes are 1 to %d.",
			start, req.EpisodeID, total)
	}
	part := &ReadPart{EpisodeID: ep.ID, EpisodeTitle: ep.Meta.Title, Language: language, TotalParagraphs: total}
	next := start
	for size := 0; next <= total; next++ {
		line := readLine(ep, next, language)
		size += utf8.RuneCountInString(line.Bulgarian) + utf8.RuneCountInString(line.English)
		if next > start && size > readPartRunes {
			break
		}
		part.Lines = append(part.Lines, line)
	}
	if next > total {
		part.IsLast = true
	} else {
		part.NextIndex = &next
	}
	return part, nil
}

func readLine(ep *Episode, index int, language string) ReadLine {
	p := ep.Paragraphs[index-1]
	line := ReadLine{Index: index, Speaker: speakerName(ep, p.Speaker)}
	if language != ReadEnglish {
		line.Bulgarian = p.BulgarianReference
	}
	if language != ReadBulgarian {
		line.English = p.English
	}
	return line
}

// speakerName turns a label such as "Host" into the speaker's name, which is
// what a listener wants to hear. Unnamed speakers keep their label.
func speakerName(ep *Episode, label string) string {
	for _, s := range ep.Meta.Speakers {
		if s.Label == label && s.Name != "" {
			return s.Name
		}
	}
	return label
}
