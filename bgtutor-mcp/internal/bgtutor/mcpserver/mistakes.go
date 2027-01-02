package mcpserver

import (
	"context"
	"path/filepath"

	"github.com/modelcontextprotocol/go-sdk/mcp"

	"git.buetow.org/bgtutor-mcp/internal/bgtutor"
)

type mistakeTools struct{ log *bgtutor.MistakeLog }

// addMistakeTools registers the mistake log for all modes. The log sits next to
// the vocabulary notebook, so all modes share it and one Git ignore rule covers both.
func addMistakeTools(s *mcp.Server, dataDir string) *bgtutor.MistakeLog {
	t := &mistakeTools{log: bgtutor.NewMistakeLog(filepath.Join(dataDir, "vocabulary", "mistakes.json"))}
	mcp.AddTool(s, &mcp.Tool{
		Name: "log_mistake",
		Description: "Log something the learner said wrong in Bulgarian, so they can be quizzed on it " +
			"later. Call it yourself after each corrected mistake, without asking. Making the same " +
			"mistake again is counted, not duplicated. Not for unknown words (save_vocabulary) or for " +
			"phrases that speech recognition may have misheard.",
	}, t.logMistake)
	mcp.AddTool(s, &mcp.Tool{
		Name: "get_mistake_quiz",
		Description: "Get the logged mistakes that are due for practice, longest overdue first. Call it at " +
			"the start of a session and offer a quiz if due_count is above zero. Ask for one at a time by " +
			"its English meaning, without saying the wrong version or the answer. Call " +
			"record_mistake_review after each; call this again at the end, because missed ones come back.",
		Annotations: readOnly(),
	}, t.quiz)
	mcp.AddTool(s, &mcp.Tool{
		Name: "record_mistake_review",
		Description: "Record how the learner did on one mistake in a quiz, once per attempt. The server " +
			"schedules it: missed ones return in this session, hinted ones the next day, and " +
			"recalled ones after growing gaps of 1 to 60 days.",
	}, t.review)
	mcp.AddTool(s, &mcp.Tool{
		Name: "list_mistakes",
		Description: "List logged mistakes, most recent first, e.g. when the learner asks what they get " +
			"wrong. times_made shows which ones repeat. To practise, use get_mistake_quiz instead.",
		Annotations: readOnly(),
	}, t.list)
	mcp.AddTool(s, &mcp.Tool{
		Name: "delete_mistake",
		Description: "Remove one logged mistake by id, e.g. one that was misheard. Only call this when the " +
			"learner asks for it or says they were misheard.",
		Annotations: &mcp.ToolAnnotations{DestructiveHint: ptr(true)},
	}, t.delete)
	return t.log
}

type logMistakeIn struct {
	Said     string `json:"said" jsonschema:"what the learner said: the whole short phrase, e.g. Той ми вижда"`
	Correct  string `json:"correct" jsonschema:"the same phrase said correctly, e.g. Той ме вижда"`
	Meaning  string `json:"meaning" jsonschema:"English meaning of the correct phrase; the quiz asks with it"`
	Category string `json:"category,omitempty" jsonschema:"one of grammar, word_choice, word_order, pronunciation, other (default other)"`
	Rule     string `json:"rule,omitempty" jsonschema:"why it is wrong, in a few words, e.g. direct object: ме, not ми"`
}

func (t *mistakeTools) logMistake(_ context.Context, _ *mcp.CallToolRequest, in logMistakeIn) (*mcp.CallToolResult, *bgtutor.MistakeResult, error) {
	res, err := t.log.Log(bgtutor.MistakeRequest(in))
	return nil, res, err
}

type mistakeQuizIn struct {
	Limit         int  `json:"limit,omitempty" jsonschema:"maximum number of mistakes to return (default 10, max 50)"`
	IncludeNotDue bool `json:"include_not_due,omitempty" jsonschema:"also return mistakes that are not due yet, for extra practice"`
}

func (t *mistakeTools) quiz(_ context.Context, _ *mcp.CallToolRequest, in mistakeQuizIn) (*mcp.CallToolResult, *bgtutor.MistakeQuiz, error) {
	res, err := t.log.Quiz(bgtutor.DrillRequest(in))
	return nil, res, err
}

type mistakeReviewIn struct {
	ID     int    `json:"id" jsonschema:"id of the mistake, from get_mistake_quiz"`
	Result string `json:"result" jsonschema:"recalled (right without help), hinted (right after a hint) or missed (you had to say it)"`
}

func (t *mistakeTools) review(_ context.Context, _ *mcp.CallToolRequest, in mistakeReviewIn) (*mcp.CallToolResult, *bgtutor.Mistake, error) {
	res, err := t.log.Review(in.ID, in.Result)
	return nil, res, err
}

type listMistakesIn struct {
	Query    string `json:"query,omitempty" jsonschema:"substring to search in the phrases, meaning and rule"`
	Category string `json:"category,omitempty" jsonschema:"only this category: grammar, word_choice, word_order, pronunciation or other"`
	Limit    int    `json:"limit,omitempty" jsonschema:"maximum number of mistakes to return (default 50, max 500)"`
}

func (t *mistakeTools) list(_ context.Context, _ *mcp.CallToolRequest, in listMistakesIn) (*mcp.CallToolResult, *bgtutor.MistakeList, error) {
	res, err := t.log.List(bgtutor.MistakeListRequest(in))
	return nil, res, err
}

type deleteMistakeIn struct {
	ID int `json:"id" jsonschema:"id of the mistake, from log_mistake, list_mistakes or get_mistake_quiz"`
}

func (t *mistakeTools) delete(_ context.Context, _ *mcp.CallToolRequest, in deleteMistakeIn) (*mcp.CallToolResult, *bgtutor.Mistake, error) {
	res, err := t.log.Delete(in.ID)
	return nil, res, err
}
