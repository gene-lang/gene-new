# Turns and rounds

This chapter explains how one conversation turn runs and how turns add up to a round: what the model receives, how its response is evaluated, which outcome kinds exist, how the turn budget, check-ins, cancellation and history policy shape the loop, and what the operator sees when a round pauses, waits or fails. After it you can predict the next request from a response, tell why a round stopped, and tune the settings that govern it.

The response grammar itself (what a model may write) is in [Writing a response](responses.md). The durable records a turn leaves are in [Records and wire contracts](protocol.md). The engines behind check-ins are in [Decisions](decisions.md).

## The loop in one picture

A user message starts a **round**. A round is a series of **turns**. Each turn sends one request to the model, evaluates the Gene response it returns, and reads the last value as the outcome:

```text
user message
  -> round admitted (receipt, request id, sequence)
     turn 1: request -> model -> response -> patch -> code -> outcome
       continue: the labeled results become the next request
     turn 2: request -> model -> response -> ...
       questions: the round waits for the operator, then resumes with [N.answers]
     turn 3: ... -> done: the reply is shown and the round ends
```

The common cases:

| The response ends with | The turn ends as | The round |
| --- | --- | --- |
| `(Outcome ^^done ^reply "...")` | done | ends; the reply is the final answer |
| `(Outcome ^prompt "...")`, or any plain value | continue | takes another turn |
| `(Outcome ^questions [...])` | questions | waits until the operator answers or dismisses |
| an error (read, runtime, patch, outcome) | error | takes another turn with `[N.error]`, up to three in a row |
| a plugin's suspending field such as `^wait` | suspend | parks under the plugin that owns the field |

Turn numbers are per session and keep counting across rounds. A request item is named `<turn>.<label>`, for example `[57.tests]`.

## The system prompt

The system message is rebuilt for every turn from `prompt` rows, ordered by priority, then joined with a blank line:

1. The response grammar (`core_response_format`, priority -100).
2. Plugin orientation from active plugins: language orientation, the Gene working sheet, working preferences, delegation and similar short sections. Rows marked pull-only are not included; their content is loaded with `doc`.
3. The context row (`core_context`, priority 100): the workspace root, the session kind, a `Current model:` line, and the lines about `discover`, `doc` and the global objects.

The model line names the provider, model, label and effort that serve this turn, so the model can answer "which model are you" directly.

> **Why:** manuals are not in the prompt. The prompt carries rules and orientation; `(discover "topic")` and `(doc "chapter/name")` load the rest on demand, which keeps every request small and cache-friendly. Prompt rows are a registry contribution: see [Registries](registries.md). The one exception is the Gene working sheet (`gene_sheet`, from the `gene_reference` plugin): about forty tested examples of lists, maps, text, numbers, files and tests. A model that was not trained on Gene needs those spellings in every turn, and looking each one up cost it a full turn, so a flash model used to spend most of a round reading docs before it wrote a file. The sheet's rows are evaluated by the test suite, so it cannot teach a name this Gene lacks.

## What the model receives

A turn sends the system message, then the session history, then the new request as the last user message:

- **History** holds the model-facing messages of the session: earlier user requests, the model's own responses, and summaries. Console output never enters history.
- **The new request** is text with one labeled item per output ([the next request](#the-next-request)). The first request of a round is the user's message. Slash-command pointers the operator attached (such as a `/view` file) come first, then the message.
- **A trigger round** starts with `[trigger <id> occurrence <occurrence>]` followed by the trigger's request text.
- **After a restart** that left patch temporaries behind, the first request carries a `[recovery]` block that lists the files to re-read.
- **Media** the operator attached to the message travels with the request. At call time images are sent as images, PDFs as text plus page images, and text files as an excerpt marked as data. See [Media](media.md).

Before the call, the `history/compact` hook may compact history ([History and recall](#history-and-recall)). The `request/prepare` hook may add items to the request ([Hooks that shape a request](#hooks-that-shape-a-request)).

## The next request

After a turn continues, the Harness builds the next request from the turn's results, in this fixed order:

1. `[N.patch]`, the result of the response's patch block.
2. Each `append_prompt` item, in call order.
3. `[N.result]`, the outcome's prompt (a plain final value, or `^prompt`).
4. `[N.error]`, if the turn failed, followed by `[repair]` when a hint exists.
5. `[N.answers]`, when the round resumes after questions.
6. Boundary items the Harness adds: `[N.plugins]` (the result of a queued plugin change), `[N.ui]` (a preview of changed views), `[N.plugin_notice]`, and `[harness_budget]`.

```text
[57.patch] applied: src/report.gene +40 -0 (new)
[57.smoke] line 7: (append_prompt "smoke" (run_smoke "fixtures/orders.csv"))
ok 12 records
[57.result] line 9: Outcome ^prompt
report written; smoke output above
```

A header from code reads `line L: <form>` with the form cut to 100 characters; an item appended by a plugin function reads `fn <name>`. A string value is sent verbatim, anything else is printed as Gene data. A repeated label gets `#2`.

Sizes are bounded: an item over 16 KiB keeps its first and last 6 KiB with an `[elided N bytes at offset 6144; read them with (append_prompt "label" ($str/slice_bytes (recall "id") 6144 12000)) ...]` marker that names the slice to read, and a request holds at most 64 KiB, after which later items become one-line stubs. `(recall "id")` returns the whole body ([History and recall](#history-and-recall)).

## Response evaluation

When the model answers, the Harness runs this pipeline for the turn. The turn holds one composition lease, so a plugin replaced meanwhile does not change under it:

1. The raw response is recorded, and its code, attachments and patch are separated ([Writing a response](responses.md)).
2. The patch, if any, is prepared and applied. A failed patch skips step 3.
3. The forms are evaluated in a child scope with a time and memory budget (`response_budget`, 600 seconds and 1024 MB by default). Tasks the code spawns are joined or cancelled when the turn ends.
4. The last value is validated as an outcome.
5. Plugin participants may validate or extend the outcome, and may defer a `done`.
6. A queued plugin change is published at the turn boundary and reported in `[N.plugins]`.
7. The turn is sealed with one `turn/end` record, and the next request is prepared.

Printing with `$print` or `$println`, in the response or in functions and tasks it starts, goes to the operator's console for that turn. It is capped at 256 KiB per turn and is never part of a request.

> **Watch out:** a turn that registers a plugin or produces media cannot finish in the same response. A `^^done` there is converted into a continuation with `[N.plugin_notice]`: `Done was deferred because this turn produced new context. Read the attached media or publication result before finishing.` Read the result, then finish in the next turn.

## Outcome kinds

Validation turns the last value into one of four kinds. A fifth result, an error, comes from any failure.

| Kind | Produced by | The loop |
| --- | --- | --- |
| `done` | `^^done` with a non-empty `^reply` | Ends the round. Unused `append_prompt` items are dropped with a console note. |
| `continue` | a prompt, a plain value, or appended items | Sends the next request and takes another turn. |
| `questions` | `^questions` | Stores the batch, sets the round to `waiting`, and stops until it is answered. |
| `suspend` | a plugin extension that asks to suspend, such as `^wait` | The owning participant parks the round. A suspend cannot finish or ask questions. |
| `error` | a read error, runtime error, failed patch, or rejected outcome | Records `[N.error]` and takes another turn, counting toward [consecutive errors](#consecutive-errors). |

A continuing outcome needs a prompt or at least one appended item. `^reply` is progress text and never finishes a round by itself.

When the operator answers a batch, the round resumes with a new turn whose request carries `[N.answers]`. Answering, dismissing and cancelling are recorded with the batch, so a restart in between applies the recorded action once. The question shape is in [Writing a response](responses.md#ask-questions).

## Rounds

A **round** is one admitted request through completion, suspension or interruption. The controller admits a round when the operator sends a message, a trigger fires, a channel delivers a message, or a delegation starts a child.

- Admission records the request id, a per-session submission sequence and a digest. Sending the same request again with the same sequence returns the first receipt. Different content with the same identity fails with `submission identity has different content`, and a stale sequence with `unexpected submission sequence`.
- One session runs one round at a time: a second message gets `this session already has a round`. A message over 64 KiB gets `Message text exceeds 64 KiB; attach the document instead.`
- Admission freezes the provider, model, effort and limits for the round. A provider that is missing or not ready refuses admission as `not_ready`; the same check runs before each turn.

| Round state | Meaning |
| --- | --- |
| `running` | A turn is in flight. |
| `waiting` | A question batch or a delegation wait is open. |
| `paused` | The turn budget or a check-in stopped the loop. The unsent request is kept. |
| `done` | The model finished. |
| `failed` | A pipeline failure, a repeated or long run of error turns, or a limit on a round that cannot pause. |
| `cancelled` | An operator or the host cancelled it. |
| `interrupted` | The host stopped while it ran; recovery marks it. |

An operator can continue a `paused` round. **Continue** admits a linked round that carries the unsent request with a fresh budget. **Continue until finished** admits successors automatically. When a decision engine is available, continuation is **checked**: see [Check-ins](#check-ins).

## The turn budget

Each round has a turn budget. Operator rounds default to 24 turns (`turn_limit`); trigger rounds default to 12 (`trigger_turn_limit`); a delegated child takes the limit its parent set. When the budget is spent and the last turn continued:

- an **operator round pauses** with reason `turn_limit`. The unsent request stays, and the next request already exists, so **Continue** resumes exactly there with a new budget;
- any other round **fails** with `turn limit reached`, and the transcript gets the final reply `The round reached its N-turn limit. Your files and conversation are saved. Send a continuation message in this conversation to finish the remaining work.`

The `budget_advisory` plugin keeps the model informed. While the round is within its limit, it adds `[harness_budget]` to the latest request:

```text
[harness_budget]
This is turn 5 of 24 in this round; 19 turns remain after this response.
```

In automatic continuation it says `Continuation across round boundaries is automatic.`, and in checked mode `This round uses periodic progress check-ins.` The item is part of the full request only; the stored settled form omits it.

> **Why:** the budget stops a runaway loop, not a long task. A paused round keeps its files, history and unsent input, so the operator decides whether to spend another budget.

Settings: `turn_limit`, `trigger_turn_limit`, `check_ins`, `check_in_turns`. See [Settings](settings.md).

## Consecutive errors

A round stops as `failed` when error turns repeat or run long. It stops after **three consecutive turns that fail with the same error** (the first line of the message, ignoring numbers, so the same mistake on another line counts as the same), or after **six consecutive error turns of any kind**. Errors that differ are progress: each tells the model something new, so a round gets the longer window while it keeps finding new problems.

```text
Stopped after 3 consecutive failed turns. Last error: <message> Send a continuation message to retry with different instructions.
```

The number is the count of consecutive error turns when the round stopped.

An error turn is one whose response could not be read or evaluated, whose patch failed, or whose outcome was rejected. A turn that fails on the response's own check, a `(fail "...")` raised in its own forms, is a model testing its work: it neither counts toward the stop nor resets it, and the turn budget and check-ins still bound a round that keeps failing it. The next request carries `[N.error]`, so the model usually fixes the problem on the first retry. Any other kind resets the count.

Pipeline failures are different and stop the round at once, with the stage that failed (`readiness`, `provider/select`, `instructions`, `history/compact`, `history/summary`, `model/call`, `response/evaluate`, `participants/...`). A provider that times out is called twice; after that the round fails with `<provider> model provider request exceeded N s (2 attempts). Continue the round to retry the same request, or increase provider_timeout_ms.` No response ran, so an operator round past its first turn keeps its unsent request (reason `provider_timeout`) and **Continue** resends exactly that request; a timeout on a round's first turn is resent as a new message.

## Cancel a turn

An operator cancels with Stop in the browser, `/cancel`, or `gene-harness cancel --round ID`. The running task is cancelled; tasks the response spawned are cancelled with it, and a model call in flight is recorded with outcome `cancelled`. The turn ends with `turn/end` reason `cancelled` and the text `Response cancelled.`

- A round that is `waiting` or `paused` is cancelled too: its question batch is dismissed with the intent to cancel, and no model call follows.
- Stopping the host cancels every running round, writes the cancelled receipts, and then cleans up. Cancelled receipts and pending questions survive the next start.
- A cancelled turn leaves its console output and its patch result in the transcript; a patch that had begun is reported as possibly partial on recovery.

## Check-ins

In a checked round the Harness asks a decision engine every `check_in_turns` task turns (default 10) whether the work is progressing, and the answer is continue or pause. A pause stops the round as `paused` with a notice, and the operator continues deliberately. A round that cannot pause (a trigger or delegated child) ends as `failed` with reason `check_in` when a check-in finds it blocked, repeating or drifting.

Three turns in a row that fail the same way, change no file and produce identical results pause the round without asking an engine. With no engine available the round is `manual`: it uses `turn_limit` alone. Each `turn/end` record carries a short `result_line` and an `evidence` map built from the turn's results, never from the response's prose; check-ins read them. The engines, verdicts and settings are in [Decisions](decisions.md).

## History and recall

History is the model-facing record; the transcript is the complete operator record. Settlement keeps old content small and stable:

- The latest request and the latest model response stay in full. Older messages are stored in their settled form once.
- An item over 16 KiB settles to a stub, `elided N bytes; (recall "id")`, after its first full request. An older attachment over 1 KiB becomes `<<<name ELIDED` with a stub body, and an older patch body becomes `# patch body elided; (recall "N.patch_body")`.
- The active round's initiating request is never compacted.
- `(recall "N.label")` returns the full verified body, also after a restart. Ids are `N.label`, `N.attachment.name`, `N.patch_body`, `summary.<digest>` and `media.<digest>`; plugins may add prefixes.

When the context grows past a threshold, **compaction** rewrites old history, in two steps. First, older model responses keep only their comment lines, `append_prompt` and `Outcome` lines. If that is not enough, one provider call summarizes whole old rounds into a single `Earlier rounds summary:` message, and the newest request stays. The summary call is recorded like any model call with purpose `history/summary`. If protected context cannot fit, the turn fails with `compaction could not fit the current context below its target` and the history is left unchanged.

The `history_basic` plugin sets the thresholds as 75% and 55% of the model's window (tokens are estimated from bytes, about 3.5 per token; `context_window` caps the window and unknown models use 128,000 tokens). A policy plugin implements the `history/compact` hook and returns:

| Field | Meaning |
| --- | --- |
| `trigger_bytes` | Compact when the context exceeds this. Required; must exceed `target_bytes`. |
| `target_bytes` | Compact down to this. Required. |
| `retain_rounds` | Round ids whose messages are never elided or summarized. |
| `elide_assistant` | Bool, default true. False keeps old responses whole. |
| `summary_instructions` | Text for the summary call. |

An invalid policy fails with a `history policy ...` message, for example `history policy trigger_bytes must exceed target_bytes`. A hook that raises is skipped and recorded as a trace; no hook means no compaction.

## Hooks that shape a request

Two hook points let a plugin shape what the model sees, both through the `hooks` registry ([Registries](registries.md)):

- `request/prepare` runs before each request is recorded. A listener receives `{session round turn round_turn limit continuation_mode task_root items}` and a `next` function, and returns the context with `items` it added or changed. An item is `{^id ^header ^value}`; `^!settled` keeps it out of the stored settled form, as `[harness_budget]` does. Calling `next` twice raises `hook <name> called next more than once`; a listener that fails is skipped with a trace record.
- `history/compact` returns the policy above.

The loop records the protocol facts itself. A plugin observes them by subscribing to `DurableRecord` and checking the record's name; see [Plugins](plugins.md).
