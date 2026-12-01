# Quick decisions and round check-ins

This chapter covers the decision service: `decide` asks a fast engine a narrow question about a small state and gets back probabilities over options you defined, and round check-ins use it to judge whether a long task should continue or stop for the operator. After it you can call `decide` from response code or a plugin, choose and configure engines, add one, and predict when a round pauses.

A quick decision writes no text and runs nothing. It is bounded by a timeout, it can only pick one of the caller's options, and the caller always has a default action. The main model is the slow, deliberate layer; a quick decision is the fast layer that only chooses among options the caller already accepts.

## Ask a decision

```gene
(decide ^use "code/review_needed"
  ^state {^diff_summary "3 files changed, tests pass" ^author "bot"}
  ^questions {^risk {^type "choice"
                     ^instructions "How risky is this change?"
                     ^criteria {^low "Small, well-tested change."
                                ^high "Touches many files or lacks tests."}}}
  ^timeout_ms 5000)
```

A successful call returns:

```gene
{^status "ok" ^engine "jev" ^model "jev-1.14.0" ^latency_ms 140 ^attempts 1 ^source "jev"
 ^answers {^risk {^choice "low" ^confidence 0.82
                  ^probabilities {^low 0.86 ^high 0.14}}}}
```

Anything else returns `{^status S ^reason "..."}` with `S` one of `unavailable`, `timeout`, `rate_limited`, `too_large`, `stale` or `error`. Always keep a default action for a non-`ok` status.

| Argument | Meaning |
| --- | --- |
| `^use` | A stable id such as `round/check_in` or `code/decide` (default `"code/decide"`): lower-case words joined by `_` and `/`, at most 64 bytes. It selects the engine and labels traces |
| `^state` | The data the questions are about; keep it small and free of numbers the engine must compare |
| `^questions` | A map of 1 to 16 question ids (lower-case snake_case) to question maps |
| `^timeout_ms` | Deadline for the whole call; default 10000, at most 120000 |
| `^fence` | Caller data; if it has an `^active` function that returns false when the answer arrives, the status is `stale` |

Engine and transport problems never raise. A malformed request is a caller bug and raises `ServiceError` with `code "invalid_request"`, for example `Questions are a map of 1 to 16 question ids.` or `A decision use is a stable id such as round/check_in.`

> **Why:** a decision sits in a control loop (a turn, a channel message). A status instead of an exception lets every caller map "no answer" to its own default without a `try`.

## Question types

| Type | Shape | Answer carries |
| --- | --- | --- |
| `choice` | `{^type "choice" ^instructions "…" ^criteria {^option "description" …}}` with 2 to 255 snake_case options | `choice`, `probabilities` per option, optional `confidence` |
| `score` | `{^type "score" ^instructions "…" ^criteria ["lowest level" … "highest level"]}` with 2 to 10 ordered levels | `score` (level index from 0), `probabilities` keyed `"0"`, `"1"`, … |
| `noul` | `{^type "noul" ^instructions "…"}` (no criteria) | `value`, one number from 0 to 1 |

Write instructions literally and positively. Describe each option so that exactly one fits.

The service checks every engine reply before it returns `ok`, so an answer is closed regardless of the engine: each requested question is answered with its type's fields, a `choice` names one of the options, every number lies in [0, 1], a score lies within its levels, and each distribution covers exactly the options and sums to 1 within 0.02 (it is then normalized). Invalid output is status `error`. Answers to questions that were not asked are dropped.

## Deadline, size and traces

- `^timeout_ms` covers the whole call: opening the engine, any retry and parsing. The service retries once, only for `rate_limited` and `error`, and only when time remains. The engine call is a supervised task that the deadline cancels, and so does cancelling the caller (Stop on a round).
- The service estimates the state, questions and the engine's prompt overhead at 2.4 bytes per token and compares that with the engine's request and per-question limits. A call that is too big returns `too_large` without being sent; the caller trims the state. An engine's own size rejection also maps to `too_large`.
- Each call appends one ignorable `decision` event to the session (use, engine, model, status, latency, attempts and answers). It never includes the state.
- The first time an engine is unreachable for a session (`unavailable`, `timeout`, `rate_limited` or `error`), the service publishes one warning notice from the `decisions` source: `Decision engine <name> is unreachable`.

## Engines and selection

`(decision_engines)` lists the installed engines and why any is unavailable (`^name ^doc ^summary ^auto ^owner ^reason`).

| Engine | What it is | Needs |
| --- | --- | --- |
| `jev` | TypeSafe's System One API (`POST /v1/systemone`). Answers in roughly 0.1 to 0.3 s. Limits 60k tokens per request and 30k per question. `^model` pins a version (default `jev-1.14.0`) | `TYPESAFE_API_KEY` in the environment |
| `model` | The questions as a JSON-only prompt through `call_model` with purpose `decision/<use>`, using its own selection: `^preset` from `models.gene`, or `^provider`, `^model` and `^effort` (default `low`). Takes seconds. The call is recorded like any model call | `^preset` or `^provider` in the decisions setting; called from a session |

The `decisions` workspace setting selects the engine ([Settings](settings.md)):

```gene
^decisions {^engine "jev" ^model "jev-1.14.0"
            ^uses {^"round/check_in" {^engine "model" ^preset "fast-judge"}
                   ^"channel/addressed" {^engine "model" ^provider "ollama" ^model "llama3"}}}
```

For each call, the entry under `^uses` for that use wins, then the default entry. With no entry, `jev` is used when it is available, otherwise the available engine with the lowest `auto` rank (`model` is never chosen automatically because it needs settings). An engine named by an entry is binding: if it is missing or unavailable the status is `unavailable` and no other engine is tried, so a selection made for privacy never falls back to a cloud engine.

> **Watch out:** check-ins send the task's request and up to 30 recent responses, including code, paths and output excerpts, to the selected engine. With `TYPESAFE_API_KEY` set and no `decisions` setting, that engine is `jev`, and TypeSafe becomes a second recipient. Select `model` on a provider you already trust, or on a local endpoint, to keep the work where it is.

Without the `decisions` plugin no engine is installed: every use applies its default and round check-ins are off, so rounds pause at `turn_limit`.

## Add an engine

A plugin contributes a row to `decision_engines` ([Registries](registries.md)):

```gene
(host .PluginHost:contribute "decision_engines"
  {^name "keyword" ^auto 90 ^summary "A local keyword classifier" ^doc "Answers choice questions by keyword match."
   ^available (fn [settings] nil)
   ^open (fn [settings] {})
   ^close (fn [resource] nil)
   ^limits (fn [settings] {^request_tokens 8000 ^question_tokens 8000})
   ^decide (fn [resource request]
     {^answers (classify request/state request/questions)})})
```

| Field | Meaning |
| --- | --- |
| `available settings` | `nil` when usable, otherwise a reason string |
| `open settings` | Returns the resource passed to `decide` and `close`; cached per row and settings, closed with the contributing activation |
| `decide resource request` | `request` has `^use ^state ^questions ^settings ^timeout_ms ^deadline_ms ^fence ^model`. Return `{^answers ^model ^usage ^call_id}` or `{^status ^reason}` with one of the statuses above |
| `limits settings` | `{^request_tokens ^question_tokens ^overhead_tokens}` |
| `auto` | Optional rank for automatic selection; lower wins |

`request/model` is a function for engines that use a configured model: `(request/model {^messages ^max_tokens})` returns `{^text ^call_id ^provider ^model}` and records the call.

## The decisions/host seam

The host owns the service and publishes it as the `decisions/host` seam with the `DecisionHost` protocol: `(decide request)`, `engines`, and `(status ^use)`. `status` returns `{^use ^engine ^source ^available ^reason ^limits}` for the engine that would answer that use. The built-in `decisions` plugin requires the seam and contributes the `jev` and `model` rows, the `decide` and `decision_engines` functions, and the Decisions settings group. Another plugin can contribute an engine row of its own, or resolve the seam to call the service directly.

## Check-in modes

A round check-in asks the service every `check_in_turns` task turns (default 10) whether an operator round should continue or pause for the operator. A check judges progress, never permission. An operator round has one of three continuation modes:

| Mode | Behavior |
| --- | --- |
| `checked` | No fixed ceiling while check-ins answer. Every `check_in_turns` task turns the loop asks the `round/check_in` use |
| `manual` | Pauses at `turn_limit` (default 24) and never asks |
| `automatic` | Continues until finished; never checks and never pauses at a limit |

New operator rounds are `checked` when the `check_ins` setting is on (the default) and an engine is available for `round/check_in`, and `manual` otherwise. **Continue** keeps a checked task checked; **Continue until finished** switches it to `automatic`. A trigger round or delegated child never uses these modes; see [Trigger rounds and child sessions](decisions.md#trigger-rounds-and-child-sessions).

## When a check runs and what it counts

The check runs once a turn's result is final and before the next request is sent. Turns that finished the task, were cancelled, asked questions or suspended for children are skipped, and so is a collection turn; the next eligible turn checks instead. The check blocks the next model call, bounded by its 10 s deadline.

Counters live on the round receipt, in task turns, which accumulate across continuation rounds:

| Field | Meaning |
| --- | --- |
| `next_check_turn` | When the next check is due: `check_in_turns` after the last check, or half that after an `uncertain` answer |
| `allowance_base` | The later of the last answered check-in and the last operator Continue |
| `allowance_source` | `check_in`, `operator` or `start` |

The effective ceiling is `allowance_base + turn_limit`. An answered check at task turn `t` sets `allowance_base` to `t`; an unanswered one only moves `next_check_turn`. Continue after a pause sets `allowance_base` to the current task turn with source `operator`.

With no answers at all, a checked round pauses at `turn_limit` exactly like a manual one: an engine outage costs at most `turn_limit` turns past the last answered check-in, and the round never pauses just because the judge was unreachable. A fallback pause keeps reason `turn_limit` and carries the last check-in's status with the notice `Paused after turn <n>: no progress check-in answered within the turn limit (last status: <status>). Continue, or tell it what to change.`

The effective ceiling replaces the numeric limit throughout the loop, including the limit turn participants receive and the delegation drain-and-collect rule ([Sub-agents](delegation.md)). Delegation therefore stays usable past 24 turns while the judge keeps answering.

## What the engine sees and how it decides

The state is untrusted model-written data, so the worst case of a manipulated answer is a missed pause.

```gene
{^setting "A coding assistant is working on the operator's request by writing code that the harness runs. …"
 ^request "Make quoted keys round-trip in the printer and the parser."
 ^latest_operator_message "Also keep the old error message."
 ^earlier_turns_omitted true
 ^turns [{^response "…" ^result "Patched src/parser.gene. Error: test_quoted_keys failed"}
         {^response "…" ^result "Error: test_quoted_keys failed"}]}
```

- `request` is the task root's original prompt (at most 16 KiB); the current round's prompt is added as `latest_operator_message` when it differs.
- `turns` are the task's last 30, across continuation rounds and restarts. A response is the recorded `turn/response` text (at most 16 KiB). A result is a short line the loop builds from its own records (kind, patched files, first error line, an output excerpt), never from the assistant's prose. No turn numbers, counts or durations are sent.
- The oldest turns are dropped until the state fits the engine's limits, and `earlier_turns_omitted` says so. If the engine still rejects the size, half the remaining turns are dropped and the check retries within its deadline.

Two questions are asked: `progress`, a `choice` among `advancing`, `verifying`, `repeating`, `blocked` and `drifting`, and `operator_now`, a `noul` ("the operator would want to look at this work before the assistant continues").

**The unchanged-loop rule** decides without an engine: when each of the last three turns has an error, the same error, no changed file and identical results, the round pauses with verdict `repeating`.

**Fusion** turns the answers into an action:

| Condition | Action and verdict |
| --- | --- |
| The rule fired | Pause, `repeating` |
| `blocked` ≥ 0.7 | Pause, `blocked` |
| `repeating` ≥ 0.7 | Pause, `repeating` |
| `drifting` ≥ 0.7 | Pause, `drifting` |
| `operator_now` ≥ 0.85 | Pause, `operator_now` |
| `advancing` or `verifying` ≥ 0.7 and `operator_now` < 0.5 | Continue, `continue` |
| Any other answer | Continue, `uncertain`; the next check comes after half the interval |
| No answer (any non-`ok` status) | Continue, `unanswered`; the `turn_limit` fallback applies |

The bands read class probabilities, never an engine's `confidence`.

## A paused round

A pause verdict is its own boundary: no further parent model call and no collection turn run, and the next request is recorded unsent. The receipt ends:

```gene
{^state "paused" ^reason "check_in" ^continuation_mode "checked" ^children_running false
 ^check_in {^key "check_in/r12/40" ^verdict "blocked" ^action "pause" ^engine "jev" ^model "jev-1.14.0"
            ^status "ok" ^latency_ms 140 ^boundary 40
            ^probabilities {^advancing 0.02 ^verifying 0.01 ^repeating 0.05 ^blocked 0.9 ^drifting 0.02}
            ^operator_now 0.2 ^rule nil ^evidence "The assistant needs something only the operator can provide, …"}
 ^notice "Paused after turn 40: The assistant needs … Continue, or tell it what to change."}
```

The `check_in` summary holds the verdict, action, engine, model, status, latency, the `progress` probabilities, `operator_now`, the rule match and the evidence. The session is flagged for attention, and the browser shows **Paused · progress check-in** with the notice. The check-in never enters model context.

**Continue**, **Continue until finished**, Stop and new input work as for any operator pause; new input replaces the paused task. Running delegated children are neither cancelled nor collected at a check-in pause. They keep running under their own budgets, and **Continue** hands them and their unseen results to the successor round. Stop, or new input that replaces the paused task, cancels them and carries their results forward ([Sub-agents](delegation.md)).

## Trigger rounds and child sessions

Rounds without an operator use the same state, questions, rule and fusion, under their initiator's own `use`:

| Use | Round | Without an answer |
| --- | --- | --- |
| `trigger/check_in` | a trigger round ([Triggers](triggers.md)), every `check_in_turns` of its own turns | runs to `trigger_turn_limit` |
| `delegation/check_in` | a delegated child, every `check_in_turns` of its own turns | runs to its own turn limit and deadline |

Nothing can pause them, because nobody can continue them. A pause verdict ends the round early as `failed` with `reason "check_in"` and the message `ended at a progress check-in (<verdict>): <evidence>`. A child's failed result with that evidence is its report to the parent. An `uncertain` check repeats after half the interval, an unanswered one at the next interval. They run only when the `check_ins` setting is on and an engine is available for the use.

A plugin initiator opts in the same way: its `initiators` row names a `^check_in` use id (the triggers plugin uses `"trigger/check_in"`), and that use can then have its own engine under `^uses`.

## Channel messages

A top-level channel message that starts work without mentioning the assistant can be screened with the `channel/addressed` use ([Channels](channels.md)). The handoff asks one `choice` question, `audience`, with options `assistant`, `people` and `unclear`, a 1.5 s deadline and only the latest message (at most 4096 bytes) as state. Only `people` at 0.7 or more holds the message back, as if the route required a mention. Any other answer and any other status keeps the route's rule. Replies in an existing thread are not asked.

## Check-in records

Each check-in is a durable `round/state` record under the key `check_in/<round>/<task turn>`. It holds the use, round, task root, boundary and session turn, the window of turns sent and trimmed, the state, question and fusion versions, engine, model, selection source, status, answers and latency, the rule match, action, verdict and evidence, a digest of the exact input, and the counters after the check. The input itself is a content-addressed blob (`input_ref`) or, for the `model` engine, the call's own `model/request` record (`model_call`).

The record is committed before the next model call. A committed boundary is never asked again, including after a restart; a check that was in flight with nothing committed is asked again, because it has no side effects. Stale and cancelled answers commit nothing.
