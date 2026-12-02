# Sub-agents

This chapter shows how a model hands independent tasks to child sessions with `delegate`, waits for them with `Outcome ^wait`, and reads their results. After it you can start, wait for, answer, continue and cancel children, and know the limits, the errors and what happens to children when a round ends or the host restarts.

A child is an ordinary durable session of kind `child`, linked to the parent round that started it. It has fresh context, shares the workspace files, and returns a compact reply and optional data to the parent. Isolation of authority is not part of the design: a child can use everything the parent can, and "do not edit files" in a brief is an instruction, not a boundary.

## Start children and wait

Stage the children, then end the turn with a wait:

```gene
(delegate "auth_audit"
  ^title "Audit auth middleware"
  ^brief "Read src/auth/** and list every route that skips the session check.
Do not edit files. Return the routes as ^result [{^route ^file ^line}].")
(delegate "slow_queries"
  ^title "Find slow queries"
  ^brief "Run tools/query_log.gene on logs/today.log and report the five slowest
query shapes with their counts, as ^result."
  ^turns 8)
(Outcome ^wait "all" ^reply "Two audits are running.")
```

`delegate` stages a child and returns `{^id ^title ^state "staged"}`. Nothing starts during the call. When the turn ends normally the host records the admissions durably and then starts the children. If the turn fails or is cancelled first, nothing starts. The next request reports `Committed child admissions: auth_audit, slow_queries. They dispatch within workspace caps.`

| Argument | Meaning |
| --- | --- |
| `id` | `[a-z0-9][a-z0-9_]{0,39}`, unique in the parent session |
| `^title` | 1 to 256 bytes |
| `^brief` | 1 to 60000 bytes; the child's whole task description |
| `^turns` | child turn limit, default 12, at most 24 |
| `^timeout_ms` | child running-time budget, default 600000 ([Limits](delegation.md#limits)) |
| `^model` | a model name within the parent's provider; the default is the parent's model and effort |

> **Why:** a blocking call would charge the child's whole run to one parent turn and lose the wait on a crash. A waiting round is durable, releases its response budget, survives restart and resumes exactly once.

> **Watch out:** `delegate` outside a model response in an owned round (for example from an operator `/run`) fails with `Delegation requires an active model response in an owned round.` (`code "round_required"`). Stage children only in turn code.

## Wait for results

`^wait` ends the turn and parks the round in `waiting`. The round resumes with a new turn when the wait is satisfied.

| Wait | Members | Satisfied when |
| --- | --- | --- |
| `"all"` | every unfinished child of the round, plus every settled result the model has not seen | every member is terminal |
| `"any"` | the same set | one member has a new terminal result or question batch |
| `["a" "b"]` | the latest admission of each listed id | every listed member is terminal |

```gene
(Outcome ^wait "any" ^reply "Waiting for the first audit.")
(Outcome ^wait ["auth_audit"] ^reply "Waiting for auth.")
(Outcome ^wait "all" ^^wake_on_questions ^reply "Wake me if a child asks.")
```

- A wait freezes its members when it registers. A follow-up from `continue_delegation` is a new member; a result the model has already seen is never a member again.
- A child waiting on a question is not terminal. It keeps an `"all"` wait open unless `^^wake_on_questions` is set. An unseen question batch always wakes an `"any"` wait.
- If the predicate already holds when the wait registers, the round continues at once with the results.
- The parent does not have to wait. It can start children and keep working; a result that settles meanwhile arrives in its next request, once.
- Do not poll in response code. A wait is the way to collect.

> **Watch out:** a wait with nothing to wait for fails with `There is no unfinished or unseen child result to wait for.` (`invalid_wait`). A listed id that is not unfinished or unseen fails with `Delegation <id> is not unfinished or unseen in this round.` `^wait` combined with `^^done` or `^questions` is rejected with `wait cannot be combined with done or questions.`

## Read results

A finished child's result becomes an ordinary item of the parent's next request, headed `[<turn>.delegation.<id>@<admission>] <title> · <state> · <child session>`, with the delegation as data:

```text
[58.delegation.auth_audit@1] Audit auth middleware · done · s-d-3f2a…
{^id "auth_audit" ^state "done" ^turns_used 6 ^reply "Found three routes…"
 ^result [{^route "/admin/export" ^file "src/auth/routes.gene" ^line 41}] ^usage {…} ^round_usage {…}}
```

The usual size handling for request items applies (head and tail, recall). The child's transcript is never inlined.

- Terminal states are `done`, `failed` (error, turn limit or deadline), `cancelled` and `interrupted`. A `failed` item carries `last_request`, the child's last request diagnostic.
- `^result` is data the child wrote in `(Outcome ^^done ^reply "…" ^result {…})`: scalars, lists and maps with string or symbol keys, at most 32 levels deep. Anything else fails with `Delegation results must be inert scalars, lists or maps; save files for other values.` `^result` requires `^^done`. Without it the parent gets the reply alone.
- `usage` is the child's token and cost use and `round_usage` the total for all children of the owning round. Unreported use is marked unknown.
- `(delegation "id")` inspects a child at any time and returns the same data (`state`, `session`, `turns_used`, `turn_limit`, `timeout_ms`, `elapsed_ms`, `questions`, `usage`, and `reply`/`result` once terminal). For an id staged in the current turn it returns `{^state "staged"}`.

### Delivery

A result is queued when the child settles and counts as seen once a parent turn's request included it and the model responded. A failed model call leaves it queued, and the next request carries it again. Each result has a stable identity (`<id>@<admission number>`), so a crash neither drops nor repeats it.

> **Why:** a `done` from a turn cannot finish the round while any result was not in that turn's request. The reply is shown as progress and the next request says `Done was deferred because this round has unfinished children or unseen results. Use (Outcome ^wait "all") to collect them.`

## Follow up, answer and cancel

```gene
(continue_delegation "auth_audit" "Also check the websocket routes.")
(answer_delegation "auth_audit" answers)
(cancel_delegation "slow_queries")
```

| Function | Effect |
| --- | --- |
| `(continue_delegation id text)` | Stage a follow-up round in a finished child, keeping its context. It is a new admission, owned by the round that continued it. |
| `(answer_delegation id answers)` | Answer the question batch a waiting child asked. |
| `(cancel_delegation id)` | Cancel an unfinished child of this round: queued, running or waiting. |

- `continue_delegation` keeps the child's provider, model and limits. It fails with `The child is unfinished; wait or cancel it before continuing.` (`busy`) while the child is unfinished, and `Continue requires an existing delegation.` (`not_found`) for an unknown id.
- A child can end with `^questions` like any session. The question shows in the child's conversation, where the operator can answer, and wakes a parent that waits with `"any"` or `^^wake_on_questions`. The first submitted answer is final: an identical retry is accepted, a conflicting one is refused. An answered child queues again for a slot, and its time in the queue is not charged to its running budget.
- `cancel_delegation` on a child of another round fails with `not_owned`. `cancel_delegation` on an id staged this turn fails with `not_found`: unstaged work disappears with the turn.
- A new `delegate` with an existing id fails with `Delegation ids are unique in a session; use continue_delegation.` (`conflict`).

## What a child is told

The child's first request is the brief with a prefix naming its origin:

```text
[delegated by s-8d1e… round 12 turn 57 · auth_audit]
You are working on one delegated task in a shared workspace. …

<the brief>
```

- The child sees no parent history. The brief must be self-contained. The workspace is shared, so pass anything large through a file the brief names.
- The child's prompt tells it to change only the files its brief assigns, to finish with `(Outcome ^^done ^reply "compact conclusion" ^result data)`, to ask a question when a decision is missing, and that it cannot delegate.
- A child cannot delegate: `delegate` in a child fails with `A child cannot delegate. Return a proposed task split to its parent instead.` (`depth_limit`). A brief can ask for a proposed split in `^result`.
- Children share the workspace. Patches from all sessions are serialized by the patch gate, but shell commands and direct `$fs` writes are not, so a brief should assign file ownership.
- The child's turns do not count against the parent's turn limit; each parent resume does.
- Rounds the operator starts in a finished child are ordinary work and are not reported to the parent.

## Rounds, limits and the last turn

A round owns every unfinished child it started. It cannot finish while any child is unfinished or a result has not reached the model, and cancelling the round cancels them all.

- `delegate` and `continue_delegation` fail on the round's last permitted turn with `No new child work is admitted on the final or collection turn.` (`turn_limit`), so a round cannot start work it has no turn left to read.
- When a round reaches its turn limit while it owns unfinished children or unseen results, it does not fail. It parks in an implicit `"all"` wait, then gets exactly one **collection turn** past the limit, so a round runs at most limit + 1 turns. The turn's `[harness_budget]` says it is the final collection turn. In it `delegate`, `continue_delegation` and `^wait` are rejected: finish with `done`. A `^wait` returned on the last permitted turn is that drain, whatever its mode.
- If the collection turn does not end in `done`, the usual round-limit policy applies: operator rounds pause, automated rounds fail.
- In a checked round the limit is the current check-in ceiling. A check-in pause neither drains nor collects: running children keep going, and **Continue** hands them and any unseen results to the continuation round ([Decisions](decisions.md)). Stop, or new input that replaces the paused task, cancels the unfinished children.

## Limits

| Setting under `delegation` | Default | Range |
| --- | --- | --- |
| `max_running` | 8 | 1 to 64: running children across the workspace |
| `max_per_parent` | 4 | 1 to 64: running children per parent round |
| `max_per_round` | 16 | 1 to 16: admissions (including follow-ups) per round |
| `turn_limit` | 12 | 1 to `max_turns`: default child turns |
| `max_turns` | 24 | 1 to 24 |
| `timeout_ms` | 600000 | 1 to `max_timeout_ms`: default child running time |
| `max_timeout_ms` | 600000 | 1 to 86400000 |

`delegation` is a workspace setting holding a map of these keys ([Settings](settings.md)); a value outside its range fails with `delegation/<key> must be an integer from 1 through <max>.`

- Children over `max_running` or `max_per_parent` are queued, not refused, so a fan-out of twelve works without the model scheduling it. Waiting and queued children hold no running slot.
- Exceeding `max_per_round` fails with `A round admits at most 16 child rounds.` (`admission_limit`).
- A child's running-time budget starts when its round is admitted, not when it is queued. A question pauses it, and resuming restores the remaining time. `^turns` and `^timeout_ms` above the caps fail with `Delegation turns must be from 1 through <max_turns>.` / `Delegation timeout_ms must be from 1 through <max_timeout_ms>.`
- A brief plus the delegation prefix may not exceed 64 KiB: `The brief and delegated instruction prefix exceed the 64 KiB prompt limit.`

## Lifetime, cancellation and recovery

A delegation is `staged` (in the turn's memory only), `queued` (durably admitted, not yet started), `running`, `waiting` (the child asked a question), then `done`, `failed`, `cancelled` or `interrupted`. Queued, running and waiting children are the round's unfinished set.

| Event | Effect |
| --- | --- |
| Parent round cancelled or failed | Admission closes first, then every unfinished child is cancelled, including a waiting child's question batch |
| Child cancelled by the operator | The parent's wait sees `cancelled` |
| Stop while the parent runs | The parent round is cancelled, with its whole unfinished set |
| Stop or crash while the parent waits | Running children become `interrupted` (never replayed); the parent keeps waiting. Queued children stay queued and dispatch after restart |
| Crash while the parent runs | The parent round becomes `interrupted` and its unfinished set is cancelled; results it never saw attach to the session's next operator request |
| Parent session deleted | Its children are deleted with it |

After a restart a waiting parent is held only if work was cut off, that is, a child was interrupted by a crash or by Stop. A held round does not resume by itself and does not dispatch its queue. Its transcript shows a recovery notice with **Continue** (release the queue and resume with the `interrupted` results) and **Cancel round** (cancel the unfinished set), and the session gets the attention flag. When nothing was cut off the parent resumes as soon as every awaited child finished, and queued children start normally.

Admission is retry-safe: the intent is recorded before any child exists, and child session and request ids are derived from the parent session, the delegation id and the admission number, so a crash after the first of several children leaves neither a duplicate nor an orphan.

## What the operator sees

- The parent transcript shows one delegation block per child (title, state, turns, elapsed time, a link to the child, **Cancel**), updated live. A follow-up adds a block for its own admission.
- Child sessions are left out of the sidebar and its search. A failed or waiting child sets attention on itself and on its parent. They can be listed with the `child` kind filter in the CLI and API, and a child's transcript has a "Delegated by" header. Pinning a parent updates its children.
- The CLI `transcript` prints a delegation block as one line per state change.

## Replace or extend delegation

The delegation host owns durable admissions, waits, delivery, scheduling, caps and recovery. The built-in `delegation` plugin contributes the five functions, the prompt policy and the `wait`, `result` and `wake_on_questions` Outcome fields through the narrow `DelegationHost` protocol (`stage`, `inspect`, `cancel`, `continue`, `answer`). `DelegationError` carries a short `code` (`round_required`, `unavailable`, `invalid_request`, `not_found`, `conflict`, `busy`, ...). See [plugin_api.gene](../../src/plugin_api.gene), [delegations.gene](../../src/runtime/delegations.gene) and [Participants](participants.md). Removing the plugin removes the functions; outstanding children stay with the host.
