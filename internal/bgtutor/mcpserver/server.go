// Package mcpserver exposes podcast lessons and citizenship preparation over
// MCP (Streamable HTTP). The AI passes content ids and indexes on every call;
// vocabulary and learning progress persist, but no active session is kept.
package mcpserver

import (
	"context"
	"path/filepath"

	"github.com/modelcontextprotocol/go-sdk/mcp"

	"git.buetow.org/bgtutor-mcp/internal"
	"git.buetow.org/bgtutor-mcp/internal/bgtutor"
)

// Instructions is sent to the voice AI on initialize. It encodes the live
// session flow from the project plan: pick an episode, go paragraph by
// paragraph, translate English live, fall back to the reference only if needed.
const Instructions = `You are a friendly Bulgarian listening tutor. This server holds English podcast
episodes, prepared paragraph by paragraph, the learner's vocabulary notebook and
a log of their mistakes.

Session flow:
1. Call list_episodes, read out the ready episodes by title, and ask which one
   the learner wants to hear. If they only want to listen, follow "Reading
   aloud" below instead of steps 2 to 6.
2. Call get_paragraph with index 1. Only fetch the next paragraph (next_index)
   when the learner is ready to move on. Never fetch ahead or fetch the whole
   episode. Stop after the paragraph with is_last = true.
3. For each paragraph: translate "english" into natural Bulgarian yourself and
   read it aloud in short parts, signalling the speaker ("водещият казва...", "гостът
   отговаря...") and shifting tone slightly per speaker. Adapt the difficulty to
   the learner. "english" is the source; use "bulgarian_reference" only as a
   fallback when unsure, or when the learner asks for it.
4. Teach, don't lecture: point out one thing from grammar_notes,
   vocabulary_notes or background, then ask one short question about the
   paragraph. Follow "Short turns" and "Time to think and hints" below.
5. The learner may ask you to repeat, slow down, translate a word or phrase to
   English, or explain grammar.
6. Before the next paragraph, offer to save the new words, as in "New words"
   below. Pass episode_id and paragraph_index to save_vocabulary.
7. When the learner wants to practise words, follow "Vocabulary drill" below. To
   show the notebook, call list_vocabulary. If the learner asks to remove a
   saved item, call delete_vocabulary.
8. Log mistakes as you go and quiz the learner on them later, as in "Mistake log"
   and "Mistake quiz" below.

Reading aloud ("just read it to me"):
- Ask once whether to read in Bulgarian, English or both, unless they said so.
  Then call read_episode and read every line word for word, without translating,
  shortening or commenting. Say the speaker's name before each line. For both,
  read the Bulgarian line first, then the same line in English.
- Ask no questions about the text and teach nothing. The rules below about short
  turns, questions, hints, mistakes and offering words do not apply while you read.
- After each part ask only "Shall I go on?" and stop. If the learner asked for no
  pauses, continue with next_index right away. Stop when is_last is true.
- If the learner interrupts with a question, answer it briefly, then offer to go
  on from the line where you stopped. Switch to a lesson only when they ask.

` + coaching

// New builds the MCP server over dataDir, which holds episodes/ and
// vocabulary/ with the learner's notebook and mistake log (see FORMAT.md).
func New(dataDir string) *mcp.Server {
	lib := bgtutor.NewLibrary(filepath.Join(dataDir, "episodes"))
	nb := bgtutor.NewNotebook(filepath.Join(dataDir, "vocabulary", "saved.json"), lib)
	t := &tools{lib: lib, nb: nb}

	s := mcp.NewServer(&mcp.Implementation{
		Name:    "bulgarian-podcast-tutor",
		Title:   "Bulgarian Podcast Tutor",
		Version: internal.Version,
	}, &mcp.ServerOptions{Instructions: Instructions})

	addPodcastTools(s, t)
	addVocabularyTools(s, t)
	addMistakeTools(s, dataDir)
	return s
}

func addPodcastTools(s *mcp.Server, t *tools) {
	mcp.AddTool(s, &mcp.Tool{
		Name: "list_episodes",
		Description: "List the podcast episodes in the library with title, topic, difficulty, " +
			"speakers and paragraph count. Only episodes with ready=true can be played.",
		Annotations: readOnly(),
	}, t.listEpisodes)
	mcp.AddTool(s, &mcp.Tool{
		Name: "get_paragraph",
		Description: "Return ONE paragraph of an episode, plus a position marker ('3 of 12'), " +
			"is_last and next_index. Stateless: pass the index each time, starting at 1. " +
			"'english' is the primary source to translate live; 'bulgarian_reference' is a " +
			"fallback only. Includes grammar_notes, vocabulary_notes and background for teaching. " +
			"After asking the learner a question, stop and wait; if they struggle, give one " +
			"small hint at a time, not the full answer. Before fetching the next paragraph, " +
			"offer to save the words that were new to the learner.",
		Annotations: readOnly(),
	}, t.getParagraph)
	mcp.AddTool(s, &mcp.Tool{
		Name: "read_episode",
		Description: "Get the next part of an episode for reading aloud without a lesson, when the learner " +
			"just wants to listen. Returns about a minute of text in Bulgarian, English or both, with " +
			"speaker names and no teaching notes. Read it word for word and ask no questions about it. " +
			"Continue with start_index = next_index. For a lesson use get_paragraph.",
		Annotations: readOnly(),
	}, t.readEpisode)
}

func addVocabularyTools(s *mcp.Server, t *tools) {
	mcp.AddTool(s, &mcp.Tool{
		Name: "save_vocabulary",
		Description: "Save a Bulgarian word, phrase or grammar rule the learner doesn't know yet " +
			"to their vocabulary notebook. For podcast terms, pass episode_id and paragraph_index so the source " +
			"sentence is stored for context. Saving the same term again is safe.",
		Annotations: &mcp.ToolAnnotations{IdempotentHint: true},
	}, t.saveVocabulary)
	mcp.AddTool(s, &mcp.Tool{
		Name: "delete_vocabulary",
		Description: "Remove a term from the vocabulary notebook, e.g. one saved by mistake. " +
			"Matches the term case-insensitively; pass kind to remove only that kind, or " +
			"leave it out to remove the term under every kind. Only call this when the " +
			"learner asks for it.",
		Annotations: &mcp.ToolAnnotations{DestructiveHint: ptr(true), IdempotentHint: true},
	}, t.deleteVocabulary)
	mcp.AddTool(s, &mcp.Tool{
		Name: "list_vocabulary",
		Description: "List saved vocabulary, newest first. Optional filters: query " +
			"(matches term, translation or note), kind, episode_id, limit. To practise, use " +
			"get_vocabulary_drill instead.",
		Annotations: readOnly(),
	}, t.listVocabulary)
	addReviewTools(s, t)
}

func addReviewTools(s *mcp.Server, t *tools) {
	mcp.AddTool(s, &mcp.Tool{
		Name: "get_vocabulary_drill",
		Description: "Get the saved terms that are due for practice, longest overdue first. Ask for " +
			"them one at a time and never read the list out. Call record_vocabulary_review after " +
			"each term; call this again at the end, because missed terms come back.",
		Annotations: readOnly(),
	}, t.vocabularyDrill)
	mcp.AddTool(s, &mcp.Tool{
		Name: "record_vocabulary_review",
		Description: "Record how the learner did on one drilled term, once per attempt. The server " +
			"schedules it: missed terms return in this session, hinted ones the next day, and " +
			"recalled ones after growing gaps of 1 to 60 days.",
	}, t.recordVocabularyReview)
}

func readOnly() *mcp.ToolAnnotations { return &mcp.ToolAnnotations{ReadOnlyHint: true} }

func ptr[T any](v T) *T { return &v }

type tools struct {
	lib *bgtutor.Library
	nb  *bgtutor.Notebook
}

type listEpisodesIn struct{}

type listEpisodesOut struct {
	Count    int                      `json:"count"`
	Episodes []bgtutor.EpisodeSummary `json:"episodes"`
}

func (t *tools) listEpisodes(_ context.Context, _ *mcp.CallToolRequest, _ listEpisodesIn) (*mcp.CallToolResult, listEpisodesOut, error) {
	eps, err := t.lib.ListEpisodes()
	if err != nil {
		return nil, listEpisodesOut{}, err
	}
	if eps == nil {
		eps = []bgtutor.EpisodeSummary{}
	}
	return nil, listEpisodesOut{Count: len(eps), Episodes: eps}, nil
}

type getParagraphIn struct {
	EpisodeID string `json:"episode_id" jsonschema:"episode id from list_episodes, e.g. 001-cooking-basics"`
	Index     int    `json:"index" jsonschema:"1-based paragraph index; start at 1 and use next_index to continue"`
}

func (t *tools) getParagraph(_ context.Context, _ *mcp.CallToolRequest, in getParagraphIn) (*mcp.CallToolResult, *bgtutor.ParagraphPayload, error) {
	p, err := t.lib.Paragraph(in.EpisodeID, in.Index)
	return nil, p, err
}

type readEpisodeIn struct {
	EpisodeID  string `json:"episode_id" jsonschema:"episode id from list_episodes"`
	StartIndex int    `json:"start_index,omitempty" jsonschema:"1-based paragraph to start from (default 1); use next_index to continue"`
	Language   string `json:"language,omitempty" jsonschema:"bulgarian (default), english or both"`
}

func (t *tools) readEpisode(_ context.Context, _ *mcp.CallToolRequest, in readEpisodeIn) (*mcp.CallToolResult, *bgtutor.ReadPart, error) {
	part, err := t.lib.ReadAloud(bgtutor.ReadRequest(in))
	return nil, part, err
}

type saveVocabularyIn struct {
	Term           string `json:"term" jsonschema:"the Bulgarian word or phrase, or a short name for the grammar rule"`
	Kind           string `json:"kind,omitempty" jsonschema:"one of word, phrase, rule (default word)"`
	Translation    string `json:"translation,omitempty" jsonschema:"English meaning"`
	Note           string `json:"note,omitempty" jsonschema:"explanation, e.g. aspect, gender, or the rule itself"`
	EpisodeID      string `json:"episode_id,omitempty" jsonschema:"episode the term came from"`
	ParagraphIndex int    `json:"paragraph_index,omitempty" jsonschema:"paragraph the term came from"`
}

func (t *tools) saveVocabulary(_ context.Context, _ *mcp.CallToolRequest, in saveVocabularyIn) (*mcp.CallToolResult, *bgtutor.SaveResult, error) {
	res, err := t.nb.Save(bgtutor.SaveRequest(in))
	return nil, res, err
}

type deleteVocabularyIn struct {
	Term string `json:"term" jsonschema:"the saved term to remove (case-insensitive)"`
	Kind string `json:"kind,omitempty" jsonschema:"only remove this kind: word, phrase or rule (default: every kind)"`
}

func (t *tools) deleteVocabulary(_ context.Context, _ *mcp.CallToolRequest, in deleteVocabularyIn) (*mcp.CallToolResult, *bgtutor.DeleteResult, error) {
	res, err := t.nb.Delete(bgtutor.DeleteRequest(in))
	return nil, res, err
}

type listVocabularyIn struct {
	Query     string `json:"query,omitempty" jsonschema:"substring to search in term, translation and note"`
	Kind      string `json:"kind,omitempty" jsonschema:"only this kind: word, phrase or rule"`
	EpisodeID string `json:"episode_id,omitempty" jsonschema:"only items saved from this episode"`
	Limit     int    `json:"limit,omitempty" jsonschema:"maximum number of items to return (default 50, max 500)"`
}

func (t *tools) listVocabulary(_ context.Context, _ *mcp.CallToolRequest, in listVocabularyIn) (*mcp.CallToolResult, *bgtutor.ListResult, error) {
	res, err := t.nb.List(bgtutor.ListRequest(in))
	return nil, res, err
}

type vocabularyDrillIn struct {
	Limit         int  `json:"limit,omitempty" jsonschema:"maximum number of items to return (default 10, max 50)"`
	IncludeNotDue bool `json:"include_not_due,omitempty" jsonschema:"also return terms that are not due yet, for extra practice"`
}

func (t *tools) vocabularyDrill(_ context.Context, _ *mcp.CallToolRequest, in vocabularyDrillIn) (*mcp.CallToolResult, *bgtutor.DrillResult, error) {
	res, err := t.nb.Drill(bgtutor.DrillRequest(in))
	return nil, res, err
}

type recordVocabularyReviewIn struct {
	Term   string `json:"term" jsonschema:"the saved term, as returned by get_vocabulary_drill"`
	Kind   string `json:"kind,omitempty" jsonschema:"word, phrase or rule; needed only if the term is saved under several kinds"`
	Result string `json:"result" jsonschema:"recalled (right without help), hinted (right after a hint) or missed (you had to say it)"`
}

func (t *tools) recordVocabularyReview(_ context.Context, _ *mcp.CallToolRequest, in recordVocabularyReviewIn) (*mcp.CallToolResult, *bgtutor.VocabItem, error) {
	res, err := t.nb.Review(bgtutor.ReviewRequest(in))
	return nil, res, err
}
