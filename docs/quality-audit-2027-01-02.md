# BG Tutor quality audit, 2 January 2027

Baseline `8b11bd7` covers the Go server and CLI, shared Flutter client, Android service, Linux runner, build scripts and documentation. The review followed control flow from library loading through grading and persistence, and from key and microphone events through Realtime and MCP calls. Tests used temporary learner records.

| Category | Critical | High | Medium | Low |
| --- | ---: | ---: | ---: | ---: |
| Defects | 0 | 2 | 4 | 2 |
| Design and test coverage | — | 0 | 2 | 0 |
| Conventions | — | 0 | 0 | 0 |
| Total | 0 | 2 | 6 | 2 |

## Priorities

1. Preserve existing learner files when their structure or version cannot be read safely.
2. Cancel held microphone input when the app loses focus or a dialog takes over.
3. Reject duplicate material and exam identifiers so the tutor uses the intended content.
4. Prevent muted microphones and speaker feedback from triggering paid responses.
5. Give missing podcast inputs a failing exit status and cover CLI behaviour.

## Findings

All ten items were fixed. Go paths are relative to `bgtutor-mcp/`. Client paths are relative to `bgtutor-flutter/`.

| Task | Severity | Baseline evidence and consequence | Change and verification |
| --- | --- | --- | --- |
| 1w5 | High | `internal/bgtutor/{vocab,mistakes,citizenship_progress}.go` initialized default records before decoding. A null or incomplete file could be replaced on the next save. | Separate missing files from existing files. Require supported versions, expected collections and valid review steps. `TestLearnerFilesRejectInvalidState` checks the original bytes after rejected writes. |
| 2w5 | Medium | `cmd/bgtutor/validate.go` returned success for zero episodes, including a nonexistent data path. | Fail validation without an episode. `TestValidateEpisodes` also proves the sample succeeds. |
| 3w5 | Medium | `citizenship.go` dropped extensions and returned the first matching ID. Two files could silently share the same lesson or exam ID. | Reject duplicates in each collection during discovery. `TestAmbiguousMaterial` checks the diagnostic and direct lookup. |
| 4w5 | High | `lib/keys.dart` waited for key up after a window switch. Missing that event could let a held question record until automatic submission. | Cancel held input on focus or route loss. Widget tests show immediate cancellation, no extra send and a working next hold. |
| 5w5 | Medium | `Session.finish` accepted a silent recording based on length. A muted Android emulator produced tiny nonzero samples and triggered a paid response. | Track forwarded bytes and reject turns with no signed 16-bit sample above 16 in absolute value. Tests preserve quiet speech above this floor and reject short recordings. Louder background noise can still register. |
| 6w5 | Low | `Tutor.chapters` announced client 0.1.0 on release 0.2.3. | Correct the MCP handshake and test its version against all three Flutter manifests. |
| 7w5 | Medium design | `CitizenshipTracker.Plan` scanned the catalog and walked the tree again for each section. Section counts and text could come from different reads. | Walk once per plan, read each included document once and reload next time. The content-edit test verifies mastery invalidation. |
| 8w5 | Medium design | The CLI had no tests for mode selection, validation outcomes, publication or server setup. | Exercise both modes, valid and malformed exams, publication, listener configuration and cancellation. |
| cw5 | Low | During verification, errcheck caught unchecked status writes after the CLI output change. A closed pipe returned success. | Propagate write errors and distinguish a successful publish from a failed status write. `TestValidateOutputFailure` expects the pipe error. |
| dw5 | Medium | A stalled playback position in `lib/echo.dart` let the tutor's voice through the hands-free filter. A synthetic stalled-clock test retained about 87% of the mean playback power. | Count microphone samples as a second clock and adjust it on strong matches. Tests require playback leakage below 1% in that fixture and preserve overlapping learner speech. |

## Checks

The baseline passed the original suites. The new regression tests reproduced the failure paths before the fixes. The final checks used the sources at `60dc0f6`.

- From `bgtutor-mcp/`, `go build ./...`, `go vet ./...`, `go test -race ./...`, `gofmt -l .`, `errcheck ./...` and `staticcheck ./...` passed. No formatting or unused code diagnostics remained.
- `go run ./cmd/bgtutor validate` found the nine-paragraph sample. Adding `--mode citizenship --data-dir ../../bgtutor-assets` validated six exams and listed 51 study documents.
- Both the test and runtime container targets built with Podman. Go statement coverage rose from 0% to 82.0% for the CLI and from 89.3% to 91.0% for the library. MCP server coverage stayed at 96.7%.
- `flutter analyze --no-pub` passed in all three packages. In the shared client, `flutter test --no-pub -r expanded` went from 22 to 26 passing tests. `dart format --output=none --set-exit-if-changed lib test tool` passed.
- Clean runner builds passed with `flutter build linux --release --no-tree-shake-icons` and `flutter build apk --debug`.
- Optional deadcode, dupl and gremlins were unavailable. No mutation or automated duplication results are claimed. Manual review checked that empty results and missing writes would fail the new assertions.

## End-to-end tests

- After powering on f3s, all three nodes reported Ready. `dart tool/all_tools.dart --live` discovered 18 tools and passed all 10 reads on the deployed 0.31.1 server. The library contained 120 study sections, 51 documents and six 20-question exams.
- All 10 reads and eight writes passed against the patched server locally and in a temporary f3s pod. The isolated pod used disposable storage for vocabulary, mistakes, progress and grading. It was removed after testing. No writes targeted the production learner records.
- The live Realtime 2.1 check transcribed synthetic Bulgarian speech, returned captions and produced 780,000 audio bytes. Both clients opened the interview lesson through f3s.
- On Linux, a virtual microphone mixed tutor output with two Bulgarian questions. The second interrupted playback, received an answer and the client resumed listening without a false turn. Holding Space interrupted playback and releasing it submitted the recording.
- On the Android emulator, a muted hold produced a silence warning without a reply. The hands-free foreground service started, a typed English answer received Bulgarian feedback and the voice changed from Marin to Cedar.
- The tests used virtual audio and an emulator. Physical microphones, Bluetooth headsets and outdoor noise remain untested. The stalled-clock regression isolates one echo failure mode. It cannot establish the cause of every false turn.

## Go hotspots

Run `~/.agents/skills/auditing-code-quality/scripts/crap-check.sh --all` in the Go module. The table shows the original top ten and additional targeted functions. CC and coverage are baseline values. Rows without a task were reviewed without a separate finding. To include functions below the top 20, run `go test -coverprofile=coverage.out ./...` and use the bundled gocrap tool with `-top 0`.

| Baseline location | Function | CC | Coverage | CRAP before | CRAP after | Task |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| `cmd/bgtutor/validate.go:49` | `validateCitizenship` | 8 | 0% | 72.0 | 10.2 | 8w5, cw5 |
| `cmd/bgtutor/serve.go:38` | `newHTTPServer` | 6 | 0% | 42.0 | 6.0 | 8w5 |
| `cmd/bgtutor/validate.go:32` | `validateEpisodes` | 5 | 0% | 30.0 | 7.0 | 2w5, cw5 |
| `internal/bgtutor/citizenship_markdown.go:116` | `validateCitizenshipTest` | 17 | 67% | 27.7 | 17.0 | — |
| `cmd/bgtutor/serve.go:61` | `serve` | 4 | 0% | 20.0 | 4.1 | 8w5 |
| `cmd/bgtutor/serve.go:91` | `isLoopback` | 4 | 0% | 20.0 | 4.0 | 8w5 |
| `cmd/bgtutor/validate.go:102` | `loadEpisodes` | 4 | 0% | 20.0 | 4.0 | 2w5 |
| `cmd/bgtutor/validate.go:119` | `reportEpisode` | 4 | 0% | 20.0 | 3.0 | 2w5, cw5 |
| `internal/bgtutor/vocab.go:202` | `validateSave` | 9 | 62% | 13.3 | 13.3 | — |
| `internal/bgtutor/citizenship_markdown.go:86` | `parseCitizenshipKey` | 13 | 90% | 13.1 | 13.1 | — |
| `cmd/bgtutor/validate.go:12` | `newValidateCmd` | 3 | 0% | 12.0 | 3.0 | 8w5 |
| `cmd/bgtutor/validate.go:81` | `newPublishCmd` | 3 | 0% | 12.0 | 4.1 | 8w5, cw5 |
| `internal/bgtutor/citizenship.go:174` | `(*CitizenshipLibrary).files` | 10 | 78% | 11.1 | 11.1 | 3w5 |
| `internal/bgtutor/citizenship_progress.go:71` | `(*CitizenshipTracker).Plan` | 10 | 82% | 10.6 | 9.3 | 7w5 |
| `internal/bgtutor/citizenship.go:90` | `(*CitizenshipLibrary).Catalog` | 7 | 86% | 7.1 | 6.0 | 7w5 |
| `internal/bgtutor/citizenship.go:123` | `(*CitizenshipLibrary).Lesson` | 7 | 88% | 7.1 | 6.0 | 7w5 |
| `internal/bgtutor/citizenship.go:149` | `(*CitizenshipLibrary).Test` | 6 | 75% | 6.6 | 2.0 | 7w5 |
| `internal/bgtutor/citizenship_progress.go:155` | `(*CitizenshipTracker).read` | 5 | 82% | 5.2 | 5.0 | 1w5 |
| `internal/bgtutor/citizenship_progress.go:173` | `planSection` | 5 | 100% | 5.0 | 5.0 | 7w5 |
| `internal/bgtutor/vocab.go:311` | `readJSONIfExists` | 4 | 88% | 4.0 | 4.0 | 1w5 |
| `internal/bgtutor/mistakes.go:212` | `(*MistakeLog).read` | 2 | 100% | 2.0 | 8.0 | 1w5 |
| `internal/bgtutor/vocab.go:304` | `(*Notebook).read` | 1 | 100% | 1.0 | 8.1 | 1w5 |

The changed-function check against `8b11bd7` passed. The highest score fell from 72 to 17. The notebook and mistake readers gained checks for malformed records, increasing their scores while keeping validation at the file boundary. File enumeration stayed at 11.1 because collision detection is a separate, fully covered function. The JSON helper and section formatter retained their existing branches.

## Assessment

The main risks were data loss on malformed input and a missed keyboard release during recording. The server separates study records from content, but its plan builder repeated discovery and parsing for each section. The client shares keyboard and microphone controls between platforms, so testing cancellation at that boundary protects both. CLI tests should check observable results, including rejection cases. The earlier mistake ID fix (gh5) has a regression test and did not recur. Root inventory found no untracked outputs, competing docs trees, glossary conflicts or stale plan files. Existing Go Task and Flutter layouts match the project instructions.
