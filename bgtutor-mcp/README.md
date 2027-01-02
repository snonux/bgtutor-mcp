# bgtutor-mcp: Bulgarian Tutor

![bgtutor. Real podcasts. Real Bulgarian. Two robots with no chill. A learner says "Здравей!", the LLM robot shouts "ЗДРАВЕЙ!!!" and the MCP robot says "Greeting received."](docs/images/banner.svg)

[![Go 1.25+](https://img.shields.io/badge/Go-1.25%2B-00ADD8?logo=go&logoColor=white)](go.mod)
[![MCP server](https://img.shields.io/badge/MCP-Streamable_HTTP-ff9b54)](#2-run-the-mcp-server)
[![License: MIT](https://img.shields.io/badge/License-MIT-4c9f58)](../LICENSE)

A standalone MCP server that turns English podcasts into voice-guided
Bulgarian listening lessons: a voice AI (Claude or ChatGPT voice mode) pulls
prepared podcast content from this MCP server paragraph by paragraph,
translates it into Bulgarian live, reads it aloud, and teaches grammar and
vocabulary along the way.

[Meet the robots](#meet-the-robots) ·
[Build](#build) ·
[Prepare an episode](#1-prepare-an-episode) ·
[Run the server](#2-run-the-mcp-server) ·
[Citizenship mode](#citizenship-mode) ·
[Android and Linux voice client](../bgtutor-flutter/README.md) ·
[Podcast tools](#podcast-tools) ·
[Container](#container-image)

Podcast validation exits with an error when the episodes directory is missing
or contains no episode folders. A missing learner file starts an empty store.
An existing one must declare format version 1 and contain its expected arrays.
If loading fails, keep a backup and restore the file from a compatible copy.

## Meet the robots

![Who does what: a coding agent turns a transcript into the library in data/episodes. Emcee, the MCP server, hands out paragraphs and files your words. Elly, the voice AI, reads, translates, explains, asks and hints. You listen, think and answer.](docs/images/how-it-works.svg)

- **Elly** is the LLM. She talks, translates and teaches, and would gladly
  invent an entire podcast if nobody stopped her.
- **Emcee** is this MCP server. He is a filing cabinet on wheels. He hands Elly
  the real paragraphs, remembers your words and has never been excited.
- **You** are the human. You do the learning, which neither robot can do for you.

![Comic 1, Elly has an idea. Learner: "Teach me Bulgarian from a podcast!" Elly: "Easy! I'll just make one up." Emcee rolls in with a page: "Or use the real one. Paragraph 1 of 9." Elly: "...or that." Elly reads: "Всяка българска баба прави баница." Learner: "I got баба and баница!" Elly: "Then you are 80% fluent!" Emcee: "Paragraph 2 of 9."](docs/images/comic-1-real-podcast.svg)

*Всяка българска баба прави баница: every Bulgarian grandmother makes banitsa.*

### Elly learns to wait

The server tells the voice AI to ask one short question, leave time to think, and
give one small hint at a time before the full answer. It is harder than it looks.

![Comic 2, The longest silence in the world. Elly: "How do you say grandmother?" Learner: "Ummm..." Some time later Elly holds her mouth shut while Emcee holds a sign: "Let the human think". Elly: "Tiny hint. It starts with ба..." Learner: "...and ends with ба?" Elly: "БРАВО!!!" Emcee: "She was 3 seconds from exploding."](docs/images/comic-2-time-to-think.svg)

### Emcee never forgets

Saved words come back in spaced-repetition drills: missed words the same day,
recalled words after 1, 3, 7, 14, 30 and then 60 days.

![Comic 3, The word that came back. Learner: "What's печиво?" Elly: "Pastry! Shall I save it?" Next lesson, Elly: "And pastry is...?" Learner: "I forgot." Emcee: "I did not." Learner: "Торта?" Emcee: "Missed. It comes back today." Much later the learner, eating banitsa, shouts "ПЕЧИВО!" Emcee: "Recalled. See you in 60 days."](docs/images/comic-3-the-word-returns.svg)

*Торта is cake. Close, but Emcee does not do close.*

Citizenship preparation is also available: [the teaching plan and MCP workflow](CITIZENSHIP.md)
cover live grammar classes, drills, interview rehearsal and mock exams.

## Build

```bash
go build -o bgtutor ./cmd/bgtutor
go test -race ./...
```

The Go module is `git.buetow.org/bgtutor-mcp`. Run these commands from
the `bgtutor-mcp/` subdirectory. Go Task provides `task`, `task test`, and `task validate`
shortcuts; use `go-task` instead of `task` where that name runs Taskwarrior.

## 1. Prepare an episode

Episodes are prepared by a coding agent, not by an API call: Claude Code,
Codex, or a Claude cloud session reads [PREPARE.md](PREPARE.md), splits the
transcript into paragraphs, translates them and writes the teaching notes
itself. In Claude Code the `bgtutor-prepare` skill loads that guide; other
harnesses find it through `AGENTS.md`. For example:

> Prepare a bgtutor episode from transcripts/morning-news.txt, level B1.

The agent writes the folder as a draft, then:

```bash
./bgtutor validate 002-morning-news   # lists every problem with the folder
./bgtutor publish 002-morning-news    # marks a valid draft as ready to serve
```

The folder format is in [FORMAT.md](FORMAT.md). A small test episode ships in
`data/episodes/001-cooking-basics` (source transcript in
`examples/`). Real episodes live in
[snonux/bgtutor-assets](https://github.com/snonux/bgtutor-assets) under
`episodes/`, not in this repository, because their transcripts come from
third-party podcasts.

## 2. Run the MCP server

```bash
./bgtutor serve                       # http://127.0.0.1:8080/mcp, no auth, local only
BGTUTOR_TOKEN=$(openssl rand -hex 32) ./bgtutor serve --addr 127.0.0.1:8080
```

| Setting | Flag / env | Default |
|---|---|---|
| Library directory | `--data-dir` / `BGTUTOR_DATA_DIR` | `data` |
| Tutor mode | `--mode` / `BGTUTOR_MODE` | `podcast`, `conversation` or `citizenship` |
| Listen address | `--addr` / `BGTUTOR_ADDR` | `127.0.0.1:8080` |
| Bearer token | `BGTUTOR_TOKEN` | none; required for non-localhost addresses |

With a token set, every `/mcp` request needs `Authorization: Bearer <token>`
or `?token=<token>` on the URL (for connector UIs that only take a URL).
`/healthz` is always open. Cross-origin browser requests to `/mcp` are rejected
with 403, with or without a token.

Transport is Streamable HTTP in stateless mode: the voice AI passes the content
id and index on every call. Vocabulary, mistakes and citizenship learning progress
are persisted; the server keeps no active lesson or exam session.

### Citizenship mode

```bash
./bgtutor validate --mode citizenship --data-dir ../../bgtutor-assets
./bgtutor serve --mode citizenship --data-dir ../../bgtutor-assets
```

![Comic 4, The mock exam. Emcee: "20 questions. 60 minutes." Learner: "No pressure." Elly: "Psst..." Emcee: "No hints in a mock, Elly." Learner: "My answer is B!" Emcee: "Cyrillic Б? Or В, which looks like B?" Learner: "Any points for confusion?" Elly: "I'd give you one!" Emcee: "No."](docs/images/comic-4-mock-exam.svg)

The connected AI follows live-class instructions: ask, listen, explain, practise
and review, one question at a time. The server exposes the full coverage plan,
individual study sections, questions, practice feedback, complete mock papers
and grading. The assets include 36 grammar chapters, interview rehearsal,
three original practice tests and three official samples. See
[CITIZENSHIP.md](CITIZENSHIP.md) for the tools and content format.

### Podcast tools

| Tool | Input | Returns |
|---|---|---|
| `list_episodes` | none | Episodes with title, topic, difficulty, speakers, paragraph count, `ready` (and why not) |
| `get_paragraph` | `episode_id`, `index` (1-based) | One paragraph: `english` (primary), `bulgarian_reference` (fallback, with a note saying so), grammar and vocabulary notes, background, speaker, `position` ("3 of 9"), `is_last`, `next_index` |
| `read_episode` | `episode_id`, optional `start_index`, `language` (bulgarian, english, both) | About a minute of whole paragraphs to read aloud without a lesson: speaker names and text, no notes, plus `is_last` and `next_index` |
| `save_vocabulary` | `term`, optional `kind` (word, phrase, rule), `translation`, `note`, `episode_id`, `paragraph_index` | The saved item; saving the same term again bumps `times_saved` |
| `delete_vocabulary` | `term`, optional `kind` | The removed items and how many; matches the term case-insensitively, under every kind unless `kind` is given |
| `list_vocabulary` | optional `query`, `kind`, `episode_id`, `limit` | Saved items, newest first |
| `get_vocabulary_drill` | optional `limit`, `include_not_due` | Saved items due for practice, longest overdue first, with `due_count` and `next_due_at` |
| `record_vocabulary_review` | `term`, `result` (recalled, hinted, missed), optional `kind` | The item with its next due time |
| `log_mistake` | `said`, `correct`, `meaning`, optional `category` (grammar, word_choice, word_order, pronunciation, other), `rule` | The logged mistake; making it again bumps `times_made` and makes it due |
| `get_mistake_quiz` | optional `limit`, `include_not_due` | Logged mistakes due for practice, longest overdue first, with `due_count` and `next_due_at` |
| `record_mistake_review` | `id`, `result` (recalled, hinted, missed) | The mistake with its next due time |
| `list_mistakes` | optional `query`, `category`, `limit` | Logged mistakes, most recent first |
| `delete_mistake` | `id` | The removed mistake, e.g. one that speech recognition misheard |

The AI logs mistakes by itself during a lesson and offers a quiz on them at the
start of a later session. Citizenship mode has the same vocabulary and mistake
tools and shares both files.

Errors (unknown episode, index out of range, episode not prepared) come back
as tool errors with a message the AI can read out, e.g. "Valid indexes are 1
to 9". The session instructions for the voice AI are sent on initialize; see
`Instructions` in `internal/bgtutor/mcpserver/server.go`. They end with
rules shared with citizenship mode (`coaching.go`): short turns, time to think,
small hints before the full answer, logging mistakes and quizzing on them,
offering to save new words, and drills. How long a silence lasts before the AI
speaks again is set by the voice app, not by this server.

The vocabulary notebook is `<data-dir>/vocabulary/saved.json` and the mistake log
is `<data-dir>/vocabulary/mistakes.json`. Citizenship progress is
`<data-dir>/citizenship-progress/saved.json`. [Study time and automatic checkpoints](CITIZENSHIP.md#automatic-checkpoints) use `citizenship-progress/study.json`. All are personal learner data and should be git-ignored.

The server logs every HTTP request to stderr, including health checks and
rejected requests. Each access log has the method, path, status, duration, and
response size. Query strings, headers, and bodies are omitted so tokens and
lesson content do not appear in the logs.

## Container image

```bash
docker build -t bgtutor:0.34.0 ..   # Dockerfile lives one directory up
docker run -e BGTUTOR_TOKEN=... -v $PWD/data:/data -p 8080:8080 bgtutor:0.34.0
```

Set `BGTUTOR_MODE=citizenship` and mount the assets repo at `/data` for citizenship
lessons; the same volume stores vocabulary, mistakes and progress.

The image runs only `bgtutor serve` (static binary on distroless), with the
library at `/data`. The k3s deployment lives in snonux/conf under `f3s/bgtutor`.

## 3. Connect a voice AI

The [Android and Linux clients](../bgtutor-flutter/) use the f3s citizenship
endpoint. For another voice client, expose the server over HTTPS.

Both Claude (custom connector) and ChatGPT (developer mode connector) need a
public HTTPS URL ending in `/mcp`. Run `bgtutor serve` with a
token behind an HTTPS tunnel or reverse proxy. A tunnel reaches the server via
localhost with a public `Host` header; that works when a token is set.

## Container runtime builds

The Dockerfile pins the Go 1.27.4 builder and the Debian 13 distroless nonroot
runtime by digest.
From the repository root, build the race-test target before publishing an image.

```sh
podman build --target test -t bgtutor-runtime-tests .
podman build --target runtime -t bgtutor:0.34.0 .
```

The test target requires only the two checked-in sample-episode JSON fixtures;
.dockerignore keeps learner notebooks, prepared libraries and credentials out
of the build context. A runtime image's nonroot default does not override an
orchestrator's explicit securityContext; verify the deployed UID separately.

## Shared client usage

In citizenship mode with a token, the apps use authenticated `POST /usage`
outside the model's MCP tool list. Each installation sends a random ID and
its cumulative daily token count, estimated USD cost and completeness flag.
The response contains the other devices' totals by date. This single-learner
service shares one ledger among holders of the server token.

The single server process serializes writes to
`citizenship-progress/api-usage.json` with private file permissions. Each sync
keeps the most recent 38 days plus today and permits tomorrow for time zone
differences. Retries keep the highest counts for each day and installation.
The OpenAI key and conversations are never part of these requests.

## Everyday Bulgarian

Run `bgtutor validate --mode conversation` or `bgtutor serve --mode conversation`
for standalone conversation practice. Citizenship mode also exposes the
eight conversation tools and the three podcast tools at the same endpoint.
The single server process owns the learner files. Run one writer per data
directory. Both modes share vocabulary, mistake reviews, usage and study time.

The [built-in catalog](internal/bgtutor/conversations/scenarios.json) contains
30 fictional situations with two complications each. To customize them, copy
the JSON array to `<data-dir>/conversations/scenarios.json`, edit it and validate.
The override replaces the entire catalog. Keep IDs stable for resume.

| Tool | Purpose |
| --- | --- |
| `list_scenarios` | Browse scene IDs, roles, goals and Bulgarian openings |
| `get_conversation_context` | Preview a scene and relevant vocabulary and corrected phrases |
| `start_conversation` | Select a scenario ID, `free`, `surprise` or `weak`. Receive a fresh talk ID and settings without a write |
| `introduce_complication` | Fetch twist 1 or 2 for the current scene |
| `save_conversation_progress` | Sync cumulative daily seconds and a checkpoint with the returned talk object |
| `resume_conversation` | Retrieve the last unfinished conversation, prompt and settings |
| `finish_conversation` | Save an approved review for the active ID after at least one reply |
| `get_conversation_stats` | Review daily seconds, completions, five recent results and a suggested level |

For example, start with `{"scenario":"restaurant","style":"roleplay","level":"A2","corrections":"natural"}`.
Use `resume.talk` for the returned talk object, `material_id` of
`talk/restaurant`, index 0 and the [checkpoint fields](CITIZENSHIP.md#automatic-checkpoints).
Save the complication number after introducing it. Timer clients send their
installation ID and daily counters. Other clients can omit both.

The server stores conversation progress, completed reviews and time in
`citizenship-progress/conversations.json`. Conversation time is a subset of
overall study time. The suggested practice level starts at A2, steps down on
a support rating and rises after two strong reviews at the same level with
at least three replies each. This is a coaching heuristic. Only a tutor with
conversation context can provide the assessment. Surprise favours new scenes
and difficult topics. Guided practice incorporates saved corrections.
