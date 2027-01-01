package bgtutor

import (
	"path/filepath"
	"testing"
	"unicode/utf8"
)

func TestReadAloudCoversEpisodeOnce(t *testing.T) {
	lib := NewLibrary(filepath.Join("..", "..", "data", "episodes"))
	for _, language := range []string{"", ReadEnglish, ReadBoth} {
		start, want := 0, 1
		for {
			part, err := lib.ReadAloud(ReadRequest{EpisodeID: "001-cooking-basics", StartIndex: start, Language: language})
			if err != nil {
				t.Fatal(err)
			}
			size := 0
			for _, line := range part.Lines {
				if line.Index != want {
					t.Fatalf("%q: got paragraph %d, want %d", language, line.Index, want)
				}
				if (line.Bulgarian != "") != (language != ReadEnglish) || (line.English != "") != (language == ReadEnglish || language == ReadBoth) {
					t.Fatalf("%q: wrong languages in %+v", language, line)
				}
				size += utf8.RuneCountInString(line.Bulgarian + line.English)
				want++
			}
			if len(part.Lines) == 0 || (len(part.Lines) > 1 && size > readPartRunes) {
				t.Fatalf("%q: part of %d lines and %d characters", language, len(part.Lines), size)
			}
			if part.IsLast {
				break
			}
			start = *part.NextIndex
		}
		if want != 10 {
			t.Errorf("%q: read up to paragraph %d of 9", language, want-1)
		}
	}
}

func TestReadAloudNamesSpeakersAndRejectsBadInput(t *testing.T) {
	lib := NewLibrary(filepath.Join("..", "..", "data", "episodes"))
	part, err := lib.ReadAloud(ReadRequest{EpisodeID: "001-cooking-basics", Language: " Bulgarian "})
	if err != nil {
		t.Fatal(err)
	}
	if part.Lines[0].Speaker != "Anna" || part.Lines[1].Speaker != "Georgi" {
		t.Errorf("speakers: %+v", part.Lines[:2])
	}
	for _, req := range []ReadRequest{
		{EpisodeID: "001-cooking-basics", Language: "german"},
		{EpisodeID: "001-cooking-basics", StartIndex: 10},
		{EpisodeID: "001-cooking-basics", StartIndex: -1},
		{EpisodeID: "999-missing"},
	} {
		if _, err := lib.ReadAloud(req); err == nil {
			t.Errorf("no error for %+v", req)
		}
	}
}
