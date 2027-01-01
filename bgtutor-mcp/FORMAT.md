# Episode folder format (v1)

The library is plain folders on disk. Adding an episode means dropping a folder
into `episodes/`. No database.

```
data/
├── episodes/
│   ├── 001-cooking-basics/
│   │   ├── meta.json          # required
│   │   ├── paragraphs.json    # required
│   │   └── audio.mp3          # optional, reference only (not served)
│   └── 002-.../
└── vocabulary/
    ├── saved.json             # created by save_vocabulary on first use
    └── mistakes.json          # created by log_mistake on first use
```

The folder name is the **episode id**. Use `NNN-short-slug` (lowercase letters,
digits, dashes). The id is what the voice AI passes to `get_paragraph`.

## meta.json

```json
{
  "format_version": 1,
  "title": "Cooking Basics: Banitsa for Beginners",
  "topic": "Food and cooking",
  "description": "A host and a chef talk through making banitsa at home.",
  "difficulty": "A2",
  "duration_minutes": 3,
  "speakers": [
    {"label": "Host", "name": "Anna", "role": "podcast host"},
    {"label": "Guest", "name": "Georgi", "role": "chef"}
  ],
  "source": {"podcast": "...", "episode_url": "...", "audio_file": "audio.mp3"},
  "status": "ready",
  "prepared_at": "2026-09-24",
  "prepared_by": "Claude Code, following PREPARE.md"
}
```

| Field | Required | Notes |
|---|---|---|
| `format_version` | yes | Always `1` for now. |
| `title` | yes | Shown to the learner when choosing an episode. |
| `topic` | no | Short topic label. |
| `description` | no | One or two sentences. |
| `difficulty` | no | CEFR level of the Bulgarian (`A1` to `C2`). |
| `duration_minutes` | no | Length of the original audio. |
| `speakers` | no | `label` must match the `speaker` field used in paragraphs. |
| `source` | no | Free-form provenance. `audio_file` is relative to the folder. |
| `status` | yes | `ready` or `draft`. Only `ready` episodes can be played. |

The paragraph count is **not** stored in meta; the server counts
`paragraphs.json`, so the two can never disagree.

## paragraphs.json

A JSON array of paragraph records, ordered, with `index` starting at **1** and
increasing by one with no gaps.

```json
[
  {
    "index": 1,
    "speaker": "Host",
    "english": "So today we're going to talk about ...",
    "bulgarian_reference": "Днес ще говорим за ...",
    "grammar_notes": [
      "Future tense: 'ще' + present-tense form (ще говорим = we will talk). 'ще' never changes."
    ],
    "vocabulary_notes": [
      {"bg": "говоря", "en": "to speak, to talk", "note": "imperfective; perfective: поговоря"}
    ],
    "background": "Optional cultural or topical context, or null"
  }
]
```

| Field | Required | Notes |
|---|---|---|
| `index` | yes | 1-based position. |
| `speaker` | yes | Label from `meta.speakers`, e.g. `Host`, `Guest`, `Narrator`. |
| `english` | yes | Original transcript text. **Primary source** for the voice AI. |
| `bulgarian_reference` | yes | Reference translation: a fallback in lessons, and the text `read_episode` reads aloud. |
| `grammar_notes` | yes | List of strings, 1 to 3 per paragraph. May be empty. |
| `vocabulary_notes` | yes | List of `{bg, en, note}`; `note` may be empty. May be empty. |
| `background` | no | String or `null`. |

### Paragraph size

A paragraph is one comfortable listening chunk: roughly **40 to 120 English
words**, one speaker, one idea. Long monologues are split at sentence
boundaries; very short back-and-forth turns may be merged only if they are by
the same speaker. This is a starting point and should be tuned after real
sessions (build step 7).

## vocabulary/saved.json

Written by the server. It is your personal notebook, so it is git-ignored.

```json
{
  "format_version": 1,
  "items": [
    {
      "id": 1,
      "term": "тесто",
      "kind": "word",
      "translation": "dough",
      "note": "neuter noun; тестото = the dough",
      "episode_id": "001-cooking-basics",
      "paragraph_index": 2,
      "context": "The English sentence it came from",
      "saved_at": "2026-09-24T10:30:00Z",
      "times_saved": 1
    }
  ]
}
```

`kind` is one of `word`, `phrase`, `rule`. Saving the same `term` + `kind`
again does not create a duplicate: it bumps `times_saved` and appends the new
note, which is a useful "this keeps tripping me up" signal for review. It also
makes the term due for practice again.

A drilled item also has a `review` object: `step`, `due_at`, `last_result`,
`last_reviewed_at`, `reviews` and `misses`. An item without one is due since it
was saved, so notebooks from older versions keep working. `recalled` moves an
item one step up (due after 1, 3, 7, 14, 30, then 60 days), `hinted` puts it back
to the 1-day step, and `missed` makes it due again at once. Items fall due four
hours early, and recalling an item before it is due does not postpone it.

## vocabulary/mistakes.json

Written by the server: what the learner said wrong, for later quizzes. It is
personal and git-ignored like the notebook, and podcast and citizenship mode
share it.

```json
{
  "format_version": 1,
  "last_id": 1,
  "items": [
    {
      "id": 1,
      "correct": "Той ме вижда",
      "said": ["Той ми вижда"],
      "meaning": "He sees me",
      "category": "grammar",
      "rule": "direct object: ме, not ми",
      "times_made": 1,
      "logged_at": "2026-12-23T18:30:00Z",
      "last_made_at": "2026-12-23T18:30:00Z"
    }
  ]
}
```

`category` is one of `grammar`, `word_choice`, `word_order`, `pronunciation`,
`other`. `correct` identifies a mistake, ignoring case, punctuation and spacing.
Making it again bumps `times_made`, adds a new wrong version to `said` and makes
it due at once. A quizzed mistake has the same `review` object, on the same
schedule, as a drilled vocabulary item.

`last_id` is the highest `id` given out so far. It never goes down, so the `id` of
a deleted mistake is not used again. A log from an older version has no `last_id`
and gets one, from the highest `id` in `items`, the next time it is written.

## Validation

`bgtutor validate [id...]` checks folders against this spec and lists every
problem; `bgtutor publish <id>` flips a valid draft to `ready`. The server also validates on load; an invalid or `draft` episode is
listed with `ready: false` and a reason, and `get_paragraph` refuses it.

## Citizenship content and progress

Citizenship mode uses the assets repo's `citizenship-test/` folder and stores
personal learning progress in `citizenship-progress/saved.json`, alongside
the shared vocabulary notebook and mistake log. Markdown lessons, practice papers, prepared
JSON official tests and progress are documented in [CITIZENSHIP.md](CITIZENSHIP.md).
Podcast format version 1 is unchanged.
