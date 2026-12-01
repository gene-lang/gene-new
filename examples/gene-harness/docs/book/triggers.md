# Triggers

This chapter covers triggers: workspace-wide schedules (heartbeat, one-shot and cron) that start a durable session and submit a request to it without an operator present. After it you can create, change, list and remove triggers, read their occurrences, and predict what a missed, overlapping or failing occurrence does.

Everything lives in the `triggers` plugin. Disabling the plugin removes its functions, route and scheduler. Rounds that triggers start use the `triggers:` initiator, so they run unattended and use the trigger limits described under [Limits and settings](triggers.md#limits-and-settings).

## Create a trigger

`create_trigger` takes one inert map and returns the stored definition:

```gene
(create_trigger
  {^id "nightly-audit" ^kind "cron" ^cron "0 3 * * *"
   ^timezone "Europe/Berlin" ^request "Audit the project."
   ^model_settings {^provider "anthropic" ^model "claude-haiku-5-5" ^effort "low"}
   ^missed "once" ^overlap "queue_one" ^retention {^keep 30}})
(list_triggers)                   # all definitions that are not deleted
(trigger_occurrences)             # every occurrence, oldest first
(trigger_occurrences ^trigger "nightly-audit")
(update_trigger "nightly-audit" {^model_settings {^effort "low"}})
(update_trigger "nightly-audit" {})   # clears the pin: follow the default again
(delete_trigger "nightly-audit")
```

Creating a definition starts future scheduled work. Create one only when the user's task calls for scheduling, and check the returned definition (`next_ms`, `timezone`) before telling the user a schedule is installed.

| Function | Result |
| --- | --- |
| `create_trigger definition` | the stored definition, plus `warnings` when the model check has any |
| `update_trigger id changes` | the stored definition; only `model_settings` may change |
| `list_triggers` | definitions sorted by `id`, each with `waiting_reason` when an occurrence is blocked |
| `delete_trigger id` | the definition with `enabled false` and `deleted true` |
| `trigger_occurrences ^trigger id` | occurrences sorted by `at_ms`; omit `^trigger` for all |

Definitions are workspace-wide and are also managed in the browser's Triggers view, the CLI and the HTTP route ([Operate triggers outside a model turn](triggers.md#operate-triggers-outside-a-model-turn)).

> **Watch out:** `delete_trigger` disables a trigger and keeps its record, so creating the same `id` again fails with `Trigger already exists`. Pick a new id. An unknown id fails with `Trigger does not exist`.

## Definition fields

| Field | Meaning |
| --- | --- |
| `id` | Required. Letters, digits, `-` and `_`, at most 100 bytes. |
| `kind` | Required: `"heartbeat"`, `"scheduled"` or `"cron"`. |
| `request` | Required non-blank text submitted as the round's request. |
| `every_ms` | Heartbeat only: positive interval. The first firing is `every_ms` after creation. |
| `at` | Scheduled only: epoch milliseconds, or UTC text `"2026-01-31T09:30:00Z"` (must end in `Z`). |
| `cron` | Cron only: five fields, minute hour day-of-month month day-of-week. |
| `timezone` | Cron only: an installed IANA name, default `"UTC"`. |
| `enabled` | Bool, default `true`. |
| `continue_session` | Bool, default `false`. See [Sessions and continuation](triggers.md#sessions-and-continuation). |
| `missed` | `"skip"` (default) or `"once"`. |
| `overlap` | `"skip"` (default) or `"queue_one"`. |
| `retention` | `{^keep N}` or `{^days N}`, exactly one. |
| `model_settings` | `{^provider ^model ^effort}`, see [Model settings](triggers.md#model-settings). |

Cron fields accept `*`, lists (`1,15`), ranges (`1-5`), steps (`*/10`, `0-30/5`) and the names `jan`..`dec` and `sun`..`sat`. When both day-of-month and day-of-week are restricted, a day matches if either does. The timezone's rules are read from the system when the trigger is created and stored with it.

Any other field is rejected with `Unknown trigger field <name>`. Validation failures raise `TriggerError` with `code "invalid_request"`; a bad cron expression or timezone raises `ScheduleError` (for example `Cron requires minute hour day-of-month month day-of-week`).

> **Watch out:** `at` without the trailing `Z` fails with `Scheduled timestamps require UTC (Z)`. A heartbeat with `every_ms 0` fails with `Heartbeat every_ms must be positive`.

## Model settings

`model_settings` pins the model for every firing of one trigger. Omit it and each firing follows the workspace's current selection; a trigger never inherits the model of the conversation that created it.

```gene
(update_trigger "nightly-audit" {^model_settings {^effort "low"}})   # default model, low effort
(update_trigger "nightly-audit" {^model_settings {^provider "anthropic" ^model "claude-haiku-5-5"}})
(update_trigger "nightly-audit" {})                                   # clear the pin
```

- A map with only `effort` follows the default model at that effort; a `model` must come with its `provider`.
- `update_trigger` replaces the stored `model_settings` with the given map, or clears it when the field is absent or `nil`. The schedule is untouched, and an occurrence that is already due uses the new value.
- A round that already started keeps the selection it resolved; a change affects only later rounds. Changing the selected model of a continued session changes only operator rounds, not triggered ones.
- An unknown provider or a malformed map fails (`Unknown provider <id>`, `Unknown model setting <key>`, `A model id requires its provider`). A provider that is not signed in, a model outside the catalog, and an effort that resolves differently are accepted and returned as `warnings` strings. The requested effort is kept and resolved again at each firing.
- There is no provider fallback. An occurrence whose provider is not ready stays due with `waiting_reason` set, publishes one workspace notification (`Trigger <id> is waiting`) and does not hold back other triggers. It starts once the provider is ready.

## Schedules and missed work

The scheduler polls every 100 ms. A definition fires when its `next_ms` has passed, creating one occurrence with id `<trigger>@<at_ms>`.

- **Heartbeat:** fires every `every_ms`. After downtime it fires once for the latest elapsed beat, never once per missed beat.
- **Scheduled:** fires once and has no next time.
- **Cron:** after downtime it fires once for the latest elapsed match.

`missed` applies only to the first tick after the scheduler starts. With `"skip"`, an occurrence that came due during downtime is recorded as `skipped` with no round. With `"once"` it is started late, with `reason "missed"`.

`overlap` applies when the trigger already has a started occurrence. With `"skip"`, the new occurrence is `skipped` with `reason "overlap"`. With `"queue_one"` it waits as `due` and starts when the running one ends; a further occurrence while one is already waiting is `skipped` with `reason "coalesced"`.

Across the workspace at most `trigger_concurrency` occurrences run; the rest wait as `due` and start once a slot is free, also after a restart. An occurrence is admitted once: a round that was already admitted is not replayed after a crash.

## Occurrences

`trigger_occurrences` returns maps with these fields:

| Field | Meaning |
| --- | --- |
| `id`, `trigger`, `at_ms` | `<trigger>@<at_ms>`, the definition id, the scheduled time |
| `state` | `"due"` (waiting to start), `"started"`, `"finished"` or `"skipped"` |
| `reason` | `"missed"`, `"coalesced"`, `"overlap"` or `"disabled"` when relevant |
| `session` | the session the work runs in |
| `round` | the admitted round id once started |
| `outcome` | the round's final state once finished (`failed`, `interrupted`, ...) |
| `waiting_reason` | why a due occurrence cannot start yet |

Per trigger, the newest `trigger_occurrence_keep` finished or skipped occurrences are kept; older ones whose session is not pinned and has no attention flag are removed.

## Sessions and continuation

Each occurrence runs in its own durable session, titled `<id> · <local time> <timezone>`, with the request text `[trigger <id> occurrence <occurrence id>]` followed by `request`. Sessions record `origin {^owner "triggers" ^trigger <id> ^occurrence <id>}`.

With `continue_session true`, an occurrence reuses the session of the trigger's most recent finished occurrence when that session still exists, so the model sees the earlier history; otherwise it starts a new session.

A round that ends `failed` or `interrupted` sets the session's attention flag so the operator sees it in the session list. A failure of the scheduler's own tick is logged as `trigger/tick_failed` and the loop continues; each firing is logged as `trigger/fired`.

Triggered rounds run without an operator, so their check-ins and question batches follow the rules in [Decisions](decisions.md).

## Retention

`retention` bounds how many sessions a trigger keeps. It is applied when the scheduler starts and then hourly.

```gene
{^keep 30}    # delete the oldest sessions beyond 30
{^days 7}     # also delete sessions idle for more than 7 days
```

- Sessions that are pinned, flagged for attention, running or waiting are never deleted.
- Among the rest, uneventful heartbeat sessions (finished with no patch, registration or attention) go first, then the least recently active.
- With `keep`, sessions are deleted until the trigger has at most `keep`; with `days`, sessions whose last activity is older than the limit are deleted. Pinned or attention sessions still count toward `keep`.
- A trigger without `retention` keeps its sessions indefinitely.

## Limits and settings

Workspace settings that shape triggered rounds ([Settings](settings.md)):

| Key | Default | Meaning |
| --- | --- | --- |
| `trigger_turn_limit` | 12 | turns per triggered round |
| `trigger_timeout_ms` | 300000 | running time per triggered round |
| `question_timeout_ms` | 86400000 | deadline for a triggered round's question batch |
| `trigger_concurrency` | 2 | unfinished triggered rounds across the workspace (applies on restart) |
| `trigger_occurrence_keep` | 256 | finished or skipped occurrences kept per trigger (applies on restart) |

## Operate triggers outside a model turn

The same operations are available to operators:

```text
gene-harness triggers list
gene-harness triggers create FILE
gene-harness triggers update ID FILE
gene-harness triggers delete ID
gene-harness triggers occurrences [ID]
```

`FILE` holds a data map as in the examples above (for `update`, the changes map). The browser API is `/api/v9/p/triggers`: `GET` lists, `POST` creates, `GET /occurrences` and `GET /<id>/occurrences` read occurrences, `PATCH /<id>` takes the `update_trigger` changes map, `DELETE /<id>` disables. Errors return `{code, message}` with 400 (`invalid_request`), 404 (`not_found`), 409 (`conflict`) and 503 otherwise.

## Triggers from a plugin

A plugin can declare triggers instead of creating them at run time. It requires the `triggers` registry and contributes rows with the same fields as `create_trigger`:

```gene
(Plugin ^id "nightly" ^requires [{^registry "triggers"}]
  ^activate (fn [host]
    (host .PluginHost:contribute "triggers"
      {^id "nightly-report" ^kind "cron" ^cron "0 6 * * *" ^request "Write the daily report."})))
```

The scheduler syncs rows on every tick. A changed row replaces the stored definition, and a row that disappears disables its trigger. A row whose id matches an operator-created trigger fails with `Plugin trigger conflicts with operator trigger <id>`. See [Plugins](plugins.md) and [Registries](registries.md).

## Ownership and replacement

The scheduler is the service of the `triggers` feature slot, and its data are feature records `triggers/definition`, `triggers/occurrence`, `triggers/watermark` and `triggers/last`. Another plugin can replace the scheduler by contributing the slot with `^takeover`; it reads the same records. Idle-session unloading and similar housekeeping belong to the host and run whether or not triggers are enabled.

The polling loop is host background work owned by the plugin's activation. A scheduler started with a plain `spawn` inside the activation callback would stop when the callback's execution budget ends, so replacements register it with `(host .PluginHost:service "scheduler" ^slot "triggers" fn)` as the built-in plugin does.
