# bgtutor-mcp

The Go server lives under `bgtutor-mcp/`. Run Go commands there.
The root Dockerfile and .dockerignore serve the f3s build.
Android and Linux have independent Flutter runners under `bgtutor-android/`
and `bgtutor-linux/`. Keep shared UI, voice and MCP logic in `bgtutor-flutter/`.
Run `flutter analyze` in all three Flutter directories and `flutter test` in
the shared one. See the platform READMEs for packaging and signing.
Never commit credentials, private learner data, signing keys or key.properties.

The Go server supports Bulgarian podcast lessons, Everyday Bulgarian conversations and citizenship practice. The binary is named
`bgtutor`; the Go module is `git.buetow.org/bgtutor-mcp`.

## Development

- Build: `go build -o bgtutor ./cmd/bgtutor` (or `task`).
- Test: `go test -race ./...` (or `task test`).
- Validate citizenship assets: `go run ./cmd/bgtutor validate --mode citizenship --data-dir ../../bgtutor-assets`.
- Validate episodes: `go run ./cmd/bgtutor validate`.
- Run locally: `go run ./cmd/bgtutor serve`.
- Build container: `docker build -t bgtutor:0.34.0 .` (from the checkout root).

The default library is `data/`; override it with `--data-dir` or
`BGTUTOR_DATA_DIR`. Set `BGTUTOR_TOKEN` to listen beyond localhost.

The Taskfile uses Go Task. On systems where `task` runs Taskwarrior, use
`go-task`, `go-task test`, and `go-task validate` instead.

## Layout under bgtutor-mcp/

- `cmd/bgtutor/`: serve, validate, and publish commands.
- `internal/bgtutor/`: episode library, citizenship lessons/exams/progress, vocabulary notebook, and mistake log.
- `CITIZENSHIP.md`: citizenship teaching plan, MCP tools and asset format.
- `internal/bgtutor/mcpserver/`: MCP tools and HTTP transport.
- `internal/version.go`: CLI and server release version.
- `data/episodes/001-cooking-basics/`: sample episode used by tests.
- `examples/`: sample source transcript.

## Episode preparation

Follow `PREPARE.md` (Claude Code: `.claude/skills/bgtutor-prepare/SKILL.md`).
Work in `bgtutor-mcp/`. The agent writes the episode itself; no LLM API is involved. `FORMAT.md`
defines the data format. Validate and publish before serving an episode.
Prepared real episodes are committed to https://github.com/snonux/bgtutor-assets
under `episodes/`; only the `001-cooking-basics` sample belongs here.
The learner's notebook and mistake log under `data/vocabulary/` are ignored by Git.

## Code guidelines

Update comments alongside code so they explain current behavior and reasoning.
When a function reaches 50 lines, try to split it into functions around 30 lines.
Keep the CLI small and place reusable behavior in `internal/`.
Use a feature branch, update documentation, and run the full test suite.
