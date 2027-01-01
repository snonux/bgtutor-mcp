# Changes

## Unreleased

- Mistake log: the AI records what the learner says wrong with `log_mistake`, and
  offers a quiz on it in a later session with `get_mistake_quiz` and
  `record_mistake_review`, on the same spacing as vocabulary. `list_mistakes` and
  `delete_mistake` show and correct the log. Existing notebooks are unchanged.
- "Just read it to me": `read_episode` returns a podcast episode in parts of
  about a minute, in Bulgarian, English or both, to be read aloud without
  questions.
- Both tutor modes now tell the AI to stop after each question so the learner can
  think, and to give one small hint at a time before the full answer. Mock exams
  stay free of hints.
- Both modes tell the AI to keep turns short for voice and to offer to save new
  words itself before moving on.
- Vocabulary drills with spaced repetition: `get_vocabulary_drill` returns the
  words that are due, and `record_vocabulary_review` schedules the next time.
  Missed words come back in the same session. Existing notebooks keep working.
- MCP Go SDK upgraded from v1.4.1 to v1.9.1. The SDK no longer rejects
  cross-origin browser requests itself, so the server now does.

## 0.31.0

- Go module path moved to `git.buetow.org/bgtutor-mcp`.
- MCP Go SDK upgraded to v1.4.1 for its security fixes (GO-2026-4773,
  GO-2026-4770).
- Container image built with Go 1.27.4 on a refreshed distroless runtime.

## 0.30.0

- Citizenship preparation with live grammar lessons, reading and listening
  drills, interview rehearsal and complete mock exams.
- Answer-key grading, saved section progress and weak-topic review.
- Citizenship asset validation through the CLI; podcast mode remains available.
