# Logging

This chapter covers the Harness log: the structured record every diagnostic is written as, the types and levels that select what is kept, where the records go, and how to read them with `gene-harness logs`, the Logs route and the workspace object. After it you can find out what a host did, raise the detail for one family, and write records from a plugin.

Every diagnostic is a record in one schema; the console, the in-process ring and the launcher's `host.log.gene` are sinks fed by the same record. Features do not print free text. The exceptions are presenters: the CLI's own result output and the browser-link line the launcher or a direct host prints.

## Read the log

```text
gene-harness logs                              # the newest 200 retained records
gene-harness logs --level warn                 # warnings and errors only
gene-harness logs --type "model/*" --session s-3
gene-harness logs --since 1795269800000 --lines 50
gene-harness logs --follow                     # keep polling
gene-harness logs --json                       # records and cursor instead of lines
```

| Option | Selects |
| --- | --- |
| `--type T` | exact type (`turn/end`) or family wildcard (`model/*`) |
| `--level L` | records at that severity or more severe: `error`, `warn`, `info`, `debug`, `trace` |
| `--session ID` | records whose target names that session |
| `--since MS` | records with `time_ms` at or after the epoch-millisecond value |
| `--lines N` | how many matching records to return (default 200) |
| `--follow` | poll every 500 ms with the returned cursor; cannot be combined with `--json` |
| `--json` | the route's records, state and cursor |

Each line is the console rendering of a record:

```text
26-10-10 SAT 14:03:22.418 INFO  turn/start | s_7 r_3 t3 | turn 3 started
```

A line starts with the date (`YY-MM-DD`), the weekday and the time. Date and time are UTC and decoration only. `(run, seq)` identifies a record.

The command reads the Logs route `GET /api/v9/logs?source=host`, which also accepts `type`, `level`, `since`, `lines`, `cursor` and any target key as a filter (`workspace`, `session`, `round`, `turn`, `call`, `command`, `input`, `plugin`, `view`, `revision`, `trigger`, `delegation`, `channel`, `request`, `client`). The editor's Logs tab uses the same route. A reply has `state` (`ok`, `gap` when records were lost between polls, `absent` when no file exists, `unreadable`), `lines`, `records` and an opaque `cursor`. Pass the cursor back to read only newer records.

> **Watch out:** a host started in the foreground may keep its output only on the terminal, so no `host.log.gene` exists. The route then answers from the host's in-memory ring: the last 2048 records of the current run only. With any filter (`--type`, `--level`, `--session`, `--since`) the route scans up to 1000 records and ignores `--lines`.

## From response code and `/run`

`workspace/.logs` queries the in-memory ring of the running host:

```gene
(workspace/.logs ^type "model/*" ^limit 20)
(workspace/.logs ^target {^session "s_7"} ^type "turn/end")
```

It returns the newest matching records, oldest first, and accepts an exact `^type` or a family wildcard `family/*`, a `^target` map that every returned record must match, and `^limit` (default 50). The ring holds 2048 records and overwrites the oldest, so use `gene-harness logs` for history across restarts.

## The record

```gene
{^schema "harness.log.v1"
 ^run "e41c9a07" ^seq 8841 ^time_ms 1795269802418 ^level "info"
 ^type "turn/start"
 ^target {^workspace "w_1" ^session "s_7" ^round "r_3" ^turn 3}
 ^message "turn 3 started"
 ^data {^model "provider/x" ^request_bytes 18211}
 ^event {^stream "s_7" ^seq 42}}
```

| Field | Meaning |
| --- | --- |
| `schema` | always `harness.log.v1` |
| `run`, `seq` | a random id allocated when the process starts, and the record's order within that run; a replacement host process gets a new `run` |
| `time_ms` | wall-clock milliseconds; display only, never an ordering across processes |
| `level` | `error`, `warn`, `info`, `debug` or `trace` |
| `type` | `family/name`; the family is the first segment |
| `target` | what the event is about; `workspace` is always present |
| `message` | one human sentence; never the only place a fact lives |
| `data` | typed detail such as counts, digests and error codes; bodies belong in blobs |
| `event` | optional `{stream, seq}` of the durable event this record projects |

A serialized record, with its newline, is at most 8192 bytes. An oversized record keeps its identity and a shortened message with `{truncated true, data_bytes N}`; if that still does not fit it becomes a `log/invalid` notice. Known secrets (the web secret and CLI credentials) are replaced by `[redacted]` before the record is bounded, so a secret cannot cross a truncation boundary, and again when the Logs route reads file lines.

## Types and targets

A type is `family/name`, and the vocabulary is open: a module or plugin defines a type by logging it, with no registration. The table below lists the well-known types that have a default level and required target keys. Any other type logs at `info` and requires no target key; pass `^level` to choose another. A plugin's types are free-form under `plugin/<id>/` and need a `plugin` target.

| Family | Types (default level) | Required target |
| --- | --- | --- |
| `host` | `start`, `ready`, `recovery_ready`, `restart_unsupported`, `stopping`, `auth_reset` (info); `port_changed` (warn) | `workspace` |
| `supervisor` | `child_started`, `child_exited`, `child_output`, `restart` (info); `output_discarded` (warn); `startup_failed` (error) | `workspace` |
| `web` | `request_failed` (error) | `request` |
| `web` | `connection_failed` (warn) | `client`, `session` |
| `turn` | `start`, `end` (info); `failed` (error) | `session`, `round`, `turn` |
| `model` | `call` (debug); `result` (info); `error` (warn) | `session`, `round`, `turn`, `call` |
| `command` | `start`, `end` (info) | `session`, `command` |
| `ui_action` | `finished` (info) | `input`, `view` |
| `composition` | `changed` (info) | `revision` |
| `plugin` | `state`, `output` (info); `error` (warn) | `plugin` (`output` also `revision`) |
| `output` | `print` (info) | `session` and `turn` or `command` |
| `mode` | `cleanup_failed` (error) | `session` |
| `housekeeping` | `failed` (error) | `workspace` |
| `docs` | `corpus_failed` (warn) | none |
| `trigger` | `fired` (info); `tick_failed` (error) | `trigger` |
| `channel` | `status` (info) | `channel` |
| `log` | `dropped` (warn); `invalid` (error) | `workspace` |

A type that is not `family/name`, a missing required target key or a value that cannot be represented is recorded as `log/invalid` and the original is dropped. A log call never raises into its caller.

Core types with a durable counterpart carry `^event {^stream ^seq}` pointing at the committed event (`turn/start` and `turn/end`, `model/result`, `command/start` and `command/end`, `composition/changed`, `plugin/state`, `channel/status`). A command's streamed `output/print` is not one durable event per chunk and carries no `event`.

## Levels

Two workspace settings choose what is kept and apply immediately ([Settings](settings.md)):

```gene
(workspace .set_settings {^log_level "debug" ^log_levels {^model "trace"}})
```

- `log_level` (default `info`) is the threshold for every family.
- `log_levels` maps a family (the first segment of a type) to its own threshold and wins for that family's types.
- A record below its threshold is never created. A value other than `error`, `warn`, `info`, `debug` or `trace` is rejected with `Log level must be error, warn, info, debug or trace.`

The host applies the table after opening the workspace and again on every settings change.

## Sinks and files

The mode, chosen from the command line, selects the console writer:

| Mode | Writer |
| --- | --- |
| `host_direct` | human text to stdout |
| `host_supervised` | Gene data records (one `(serde_v1 {...})` line each) to stdout, read by the launcher |
| `recovery` | human text to stdout |
| `cli` | human text to stderr |
| `silent` | no console writer (specs) |

Before the mode is chosen, records go to the ring and to stderr as text.

A supervised host (the usual way to run one) is read by the launcher, which frames complete lines, accepts a line as a record only when it parses and fits the budget, and wraps every other line as `supervisor/child_output`. A raw line over the budget is discarded and reported as `supervisor/output_discarded` with its byte count. The launcher is the only writer of the retained file:

```text
<workspace>/.gene-harness/host.log.gene      # active segment
<workspace>/.gene-harness/host.log.1.gene    # the previous segment
```

It rotates before a record would push the active segment past 1 MiB, keeps one previous segment, and never splits a record across segments. Reading therefore returns at most about 2 MiB of history. A reader's cursor names a segment, an offset and a digest of the prefix it read, so a rotation is told apart from a continuation and a lost range is reported as a `gap`.

## Log from a plugin

A plugin writes records with `plugin_log`, which binds a logger to its host:

```gene
(import Plugin PluginHost plugin_log ^from "../plugin_api")
(fn activate [host]
  (let log (plugin_log host))
  (log "synced 3 rows" ^level "info" ^type "sync" ^data {^rows 3}))
```

The record's type is `plugin/<plugin id>/sync` and its target carries `{^plugin <plugin id>}`, so a plugin cannot write as another plugin. `^type` defaults to `log` and is cut at 64 bytes; `^level` defaults to `info` and a level outside the five is recorded as `log/invalid`; `^data` and `^event` are optional. Plugin records follow `log_level` and a `log_levels` entry for the family `plugin`.

A plugin can also follow the log live:

```gene
(host .PluginHost:subscribe_log {^type "model/*" ^target {^session "s_7"} ^capacity 256}
  (fn [record] (handle record)))
```

The selector is a map (`^type` exact or `family/*`, `^target` that all must match, `^capacity` 1 to 4096). The subscription belongs to the activation and closes with it. The queue never waits on the plugin: when it is full the record is dropped and the next delivery is a synthetic `log/dropped` record with `^data {^count N ^from SEQ ^to SEQ}`. Browser sockets get `log` frames the same way, with a separate sequence, so a slow browser loses diagnostics without disturbing state delivery.

## Core code

Code inside the Harness imports `log_event` from `src/kernel/log.gene` and supplies the type's required target keys itself or through `log_scope`:

```gene
(log_event "turn/start" $"turn ${n} started"
  ^target {^turn n} ^data {^model m ^request_bytes size})
```

- `^target` is merged over the ambient target. `(log_scope target body)` runs `body` with `target` merged into the context, so the turn loop, commands, UI actions and view rendering give nested records their session, round, turn, command, input, view or revision.
- `^level` defaults to the catalog level for the type.
- `^data` is a map or a zero-argument function. The function runs only when the record is emitted, so hot paths build detail lazily.
- Specs call `(log_reset ^strict true ^quiet true)` to make invalid calls raise instead of becoming `log/invalid`.
- `tests/unit/runtime/no_raw_print_spec.gene` rejects raw prints in `src/**/*.gene`; use `log_event`.
