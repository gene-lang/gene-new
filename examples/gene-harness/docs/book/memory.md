# Workspace memory

This chapter shows how a model saves a sourced note when it finishes a request, how later requests receive relevant notes, and how an operator lists, corrects or forgets them. After it you know what is saved, what is only a hypothesis, and what forgetting does and does not erase.

Memory is workspace-local and operator-visible. Only a round the **user** started can save notes. User, child and trigger rounds all receive relevant notes, and all are told when a note they received is withdrawn. A note is reference data, never an instruction: current instructions and project rules govern.

## Save a note

Add `^memory` to the final `done`. It is a short literal list; omit it when nothing is worth remembering.

```gene
(append_prompt "tests" ($os/exec "gene" "test"))
(Outcome ^prompt "Inspect the test result." ^reply "I ran the tests.")
```

On a later turn, once you have read that output:

```gene
(Outcome ^^done
  ^reply "The import now works, and the integration test passes."
  ^memory [
    {^kind "decision"
     ^key "storage.primary"
     ^text "This project uses SQLite for local persistent state."
     ^evidence ["user.request"]}
    {^kind "lesson"
     ^key "imports.csv.empty_header"
     ^text "For this importer, reject an empty CSV header before writing rows."
     ^evidence ["2.tests"]
     ^tags ["csv" "import"]}])
```

| Field | Meaning |
| --- | --- |
| `kind` | `preference`, `fact`, `decision` or `lesson` |
| `key` | short semantic key, `a-z 0-9 . _ : / -`, at most 128 bytes; an index hint, never a path |
| `text` | one self-contained statement, at most 1 KiB; include when it applies |
| `evidence` | one to four handles (below) |
| `tags` | optional, at most eight search hints |
| `replaces` and `expected_revision` | correct an existing note; both are required together |

Limits: five candidates and 8 KiB per `done`. A proposal that is too large is rejected whole, never truncated. Unknown fields are rejected. The host sets the id, revision, dates and status; a response cannot.

> **Why literal:** the `^memory` subtree is quoted when the response is rewritten, so nothing inside it runs. A call, symbol or interpolation there is rejected as data. This keeps notes inspectable; it is a quality rule, not a sandbox for the rest of the response.

### Evidence

| Handle | Resolves to |
| --- | --- |
| `user.request` | the round's unchanged prompt; a **user statement** |
| `N.user` | the host label above a user's request on turn N, in this round or an earlier one; a **user statement** |
| `N.answers` | the operator's answers rendered on turn N (not in a child session); a **user statement** |
| `N.label` | an output rendered on an earlier turn N of this session; a **response output** |
| `cN.name` | an operator command attached to a request, such as `c3.view`; **tool output** |

The host writes `[N.user]` directly above the user's own words on the first turn of every user round, below any command attachments, and records the exact text. `(recall "N.user")` returns that text without the label or the added context. A trigger or child prompt gets no label, and `user` is reserved: a response that prints `(append_prompt "user" ...)` receives `N.user#2`, which counts as a response output. A request that merely looks like `N.user` in older history has no host record and is refused. A note quoting a command shows the command's output, never the command line.

Evidence must come from an earlier turn: `done` drops its own appended output, so the model cannot have observed it. Run a verification, read its result, then finish. An unknown, pruned or same-turn handle rejects that candidate. The host copies a bounded excerpt and a digest of the source into the note, so the quote survives the conversation.

A note whose evidence is all direct user input is a `user_statement`. Any other note is an `inference`: a hypothesis with its quote beside it. Acceptance is a separate host decision from your wording, and a quote does not prove the claim.

### When a proposal is not saved

- A `done` that is deferred (plugin work, media, children) saves nothing. The next request says `Memory proposals were not saved; include them again in the final done.`
- A rejected candidate does not fail the reply. The next round start in that session reports `[harness_memory] last round: 1 saved, 1 rejected (reason).` once.
- Child and trigger rounds are rejected quietly in their receipt, with no advice and no feedback item.
- The same statement saves once. A different statement under an active key is stored as a visible `conflicted` note and is not injected until an operator or a `replaces` correction resolves it.

## Recall

At the start of a round the host adds a `[harness_memory]` item: pinned notes first, then notes whose key, tags or text match the request, at most eight notes and about 4 KiB. A revision still present in retained history is not repeated. Nothing matching means no item.

```gene
(append_prompt "known" (memory_search "csv import" ^limit 3))
(append_prompt "note" (memory_get "mem_0123456789abcdef"))
(append_prompt "why" (memory_sources "mem_0123456789abcdef"))
```

`memory_search` ranks active, applicable notes lexically. These calls record the revisions a session received even when the response never prints them, so a later withdrawal reaches it.

## Operator controls

| Command | Effect |
| --- | --- |
| `/memory` or `/memory list` | active and conflicted notes |
| `/memory all` | every note with its status |
| `/memory pin ID`, `/memory unpin ID` | always inject, or stop |
| `/memory correct ID REVISION TEXT` | new revision sourced to the operator; resolves a conflict |
| `/memory forget ID` | withdraw a note |
| `/memory export` | write a Markdown snapshot to the state directory |

A correction or forget never rewrites a session. Each session that received the note gets one settled notice at its next model call, for example `[harness_memory] mem_x@2 (storage.primary) was withdrawn by the operator on 2026-10-31; do not rely on that note or its earlier summaries.` Unloaded sessions are told when they next run.

> **Watch out:** forget means *stop using this as guidance*. It removes the note from lookup and from injection. It does not erase the original user message, assistant replies, summaries, transcripts or older checkpoints. The model is told to disregard the note; that is guidance, not enforcement.

A forget is durable before it is applied: the host writes a small deletion floor file (`memory_floor` beside the event store) with note ids and digests only, then records the tombstone. The floor wins after a crash or a checkpoint fallback, and replaying the receipt that created a forgotten note cannot bring it back.

## The memory view

Turn on workspace views once with `(ui_configure {^^enabled})`, then open **Memory**. It lists live notes (or all of them, with history) with their kind, provenance label, date and quoted evidence, and offers pin or unpin, forget, a correction form, and a list of likely duplicates. A duplicate pair is nominated by word overlap; nothing is merged until you choose which note to keep, and the other note's evidence is folded into it before it is forgotten. These controls are view actions, not functions, so response code cannot call them.

## Deleting a conversation

Notes outlive the conversation that taught them: each carries its own quoted excerpts, so deletion removes no evidence. The delete dialog says so and has one checkbox, **Forget notes learned in this conversation**. `DELETE /sessions/ID` takes `memory: "keep"` (default) or `"forget"`. An admission that has not run yet is settled first, because its only recovery reference is the session entry deletion discards. Work still running refuses the delete before anything is forgotten. Forget uses the ordinary floor-first path, so later sessions are told too.

## Compaction

A summary replaces old rounds, and a model-written summary may drop a withdrawal notice. When history is compacted, the summary call is told which notes this session received have since been withdrawn or replaced, and the host appends the same reminder after the summary text. The reminder covers every note the session ever received, not only the ones after its last notice.

## Storage and recovery

Notes live in the `workspace:memory` stream of the event store, changed only by one `memory/batch` event per round. A round that proposed memory records `memory_ref` (a digest of an inert candidate blob) and a small `memory_summary` in its receipt, and hints `memory_round`, `memory_receipt_ref` and `memory_finished_at` on its session index entry. Admission runs after the receipt is durable. If the host stops between the two, startup admits exactly the rounds whose hint has no processed marker, in completion order, without evaluating anything. A failing candidate gets one terminal `admission_error` batch and is not retried on every boot.

## Workspace instructions file

The operator's standing rules for a workspace belong in `.gene-harness/AGENTS.md`, not in memory. The host reads it once when a round is admitted and puts its text in that round's system prompt, so every turn of the round sees the same bytes. Editing the file changes a session's cached prefix once, at its next round.

- A missing file is normal and adds nothing.
- A file over 16 KiB, a directory, or text that is not UTF-8 is not loaded. The prompt says so, so the model reports the gap instead of guessing; nothing is truncated.
- The receipt records the file's status, size and digest, never its text.
- Notes can neither edit nor supersede this file. Memory is what the agent learned; this file is what the operator decided.

## Not in this version

Search is a bounded lexical scan, not an index or embedding. Model-based consolidation, embeddings and full redaction of old transcripts and checkpoints are not implemented. If both an admission and its terminal-error record fail while later rounds continue, only the latest round's recovery hint is kept. Deletion-floor entries are never pruned.
