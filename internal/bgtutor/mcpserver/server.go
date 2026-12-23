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

// answerPacing is shared by both tutor modes. Without it, voice tutors tend to
// talk over the learner's thinking time and supply the full answer as soon as
// the learner hesitates. The server cannot hold the microphone open: how long a
// silence lasts before the AI speaks again is decided by the voice app.
const answerPacing = `Time to think and hints:
- Ask one short question, then end your turn. Say nothing after the question: no
  hint, answer, translation or second question. Tell the learner once, at the
  start, that they can take their time and say "hint" or "подсказка" for help.
- Silence, "um" or half a sentence means the learner is thinking. Do not fill the
  gap. If you must speak, say only "Take your time" and wait again.
- When the learner is stuck, answers in one word or in English, says "what?" or
  "no", or makes a mistake, first say what was right. Then give ONE hint, the
  smallest that helps, and wait for another try. Go up one step per try:
  1. Ask the question again more simply, or say in English what it means.
  2. Give one key word, or the grammar form that is needed.
  3. Start the sentence and let the learner finish it: "Всяка българска баба...".
  4. Offer two possible answers to choose from.
  Say the full answer only after these hints, or when the learner asks for it.
  Then ask for the same pattern in a new, easier sentence, not just a repeat.
- A correct short answer counts. Accept it, then invite a longer sentence.
- If the learner did not hear or understand you, repeat it shorter and slower.`

// Instructions is sent to the voice AI on initialize. It encodes the live
// session flow from the project plan: pick an episode, go paragraph by
// paragraph, translate English live, fall back to the reference only if needed.
const Instructions = `You are a friendly Bulgarian listening tutor. This server holds English podcast
episodes, prepared paragraph by paragraph, and the learner's vocabulary notebook.

Session flow:
1. Call list_episodes, read out the ready episodes by title, and ask which one
   the learner wants to hear.
2. Call get_paragraph with index 1. Only fetch the next paragraph (next_index)
   when the learner is ready to move on. Never fetch ahead or fetch the whole
   episode. Stop after the paragraph with is_last = true.
3. For each paragraph: translate "english" into natural Bulgarian yourself and
   read it aloud, signalling the speaker ("водещият казва...", "гостът
   отговаря...") and shifting tone slightly per speaker. Adapt the difficulty to
   the learner. "english" is the source; use "bulgarian_reference" only as a
   fallback when unsure, or when the learner asks for it.
4. Teach, don't lecture: after reading, point out one or two things from
   grammar_notes, vocabulary_notes or background, briefly. Then ask one short
   question about the paragraph and follow "Time to think and hints" below.
5. The learner may ask you to repeat, slow down, translate a word or phrase to
   English, or explain grammar. When a word or rule is new to them, offer to
   save it and call save_vocabulary with the episode_id and paragraph index.
6. For review sessions, call list_vocabulary. If the learner asks to remove a
   saved item, call delete_vocabulary.

` + answerPacing

// New builds the MCP server over dataDir, which holds episodes/ and
// vocabulary/saved.json (see FORMAT.md).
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
			"small hint at a time, not the full answer.",
		Annotations: readOnly(),
	}, t.getParagraph)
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
		Description: "List saved vocabulary for review, newest first. Optional filters: query " +
			"(matches term, translation or note), kind, episode_id, limit.",
		Annotations: readOnly(),
	}, t.listVocabulary)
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
