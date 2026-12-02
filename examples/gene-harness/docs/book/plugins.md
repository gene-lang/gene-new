# Writing a plugin

This chapter covers writing, publishing and managing a workspace plugin: a Gene module that adds functions, commands, docs, hooks, providers or UI to the Harness without changing the Harness itself. After it you can publish a plugin from a conversation, replace or revert it, and repair a workspace whose plugin fails.

A plugin is one `(mod plugin ...)` form with an `init` function that returns a `Plugin`. The model publishes it with `register_plugin`, the Harness activates it at the end of the turn, and the next request reports the result. The kinds of rows a plugin can contribute are in [Registries](registries.md), turn callbacks and checked Outcome fields in [Participants](participants.md), and search in [Discovery](discovery.md). The reference for `Plugin`, `PluginHost` and the plugin functions is generated from the source; this chapter teaches the workflow.

## A minimal plugin

A plugin is a quoted module that imports `Plugin` and `PluginHost`, defines `init`, and contributes rows in `activate`. This one adds a documented function:

```gene
(let source
  (quote (mod plugin
    (import Plugin PluginHost ^from "src/plugin_api.gene")
    (fn count_lines [text : Str] : Int
      (let lines ($str/split text "\n"))
      (let kept ($filter lines (fn [line] (!= ($str/trim line) ""))))
      kept/.size)
    (fn init [descriptor]
      (Plugin ^id "line_counter"
        ^activate (fn [host]
          (host .PluginHost:contribute "docs"
            {^name "line_counter/usage" ^summary "Counting nonempty lines of text."
             ^tags ["lines" "text"] ^text "Call (count_lines text). Blank lines do not count."})
          (host .PluginHost:contribute "functions"
            {^name "count_lines" ^doc "Count the nonempty lines of a string."
             ^tags ["lines" "text"] ^docs ["line_counter/usage"] ^fn count_lines})))))))
(append_prompt "plugin" (register_plugin "line_counter" source))
(Outcome ^prompt "Read the publication result, then call count_lines.")
```

The next request carries `[1.plugins]` with `line_counter: active (revision 1); sha256:...`. In the following turn the function is bound by name:

```gene
(count_lines "a\n\nb\n")  # 2
(discover "lines")        # lists count_lines and its doc chapter
(doc "line_counter/usage")
```

> **Why:** Executable code lives inside functions, so loading the module runs nothing. The Harness reads the module, calls `init` under a small budget, and only then queues the change.

## The Plugin descriptor

`init` receives a `DescriptorContext` (`module_id`, `core_interface`) and returns a `Plugin`; it must not touch the host. Its fields:

| Field | Meaning |
| --- | --- |
| `^id` | Required. Must equal the id given to `register_plugin`; otherwise registration fails with `plugin descriptor id X does not match Y`. |
| `^activate` | Required callable `(fn [host] ...)`. Contributes rows through the `PluginHost` it receives. |
| `^deactivate` | Optional `(fn [host] ...)` that runs when the activation retires. |
| `^provides` | Optional list of `[registry key]` pairs, such as `[["functions" "count_lines"]]`. Declared capabilities that the plugin manager shows next to the rows actually observed. |
| `^requires` | Optional list of dependencies; see [Requirements](#requirements). |
| `^events` | Optional list of durable event types `{^name ^version ^ignorable ^schema}` the plugin may emit with `emit_event`. Each needs all four fields. |

Plugin ids are at most 64 bytes and cannot contain `/`, `\`, `..`, `:` or a NUL.

## Requirements

`^requires` makes a plugin wait until what it needs exists. A string names a seam, `{^registry "name"}` a registry, and `["registry" "key"]` one row:

```gene
(Plugin ^id "reviewer"
  ^requires ["media/host" {^registry "turn_participants"} ["reviewers" "main"]]
  ^activate (fn [host] nil))
```

The plugin stays `pending` until every requirement exists, returns to pending if one disappears, and activates again when it returns. A requirement may be installed before its provider. The plugin manager resolves each requirement to its current provider and lists direct and transitive dependents.

A malformed requirement fails the descriptor: `registry requirement must be {^registry NAME}`, `plugin requirement pair needs registry and key`, or `seam requirement must be a nonempty string`.

## What the PluginHost offers

`activate` receives an opaque `PluginHost`. Each message below reads or changes only this plugin's activation:

| Message | Use |
| --- | --- |
| `contribute registry row`, `replace_contribution registry row` | Add or take over a row. See [Registries](registries.md). |
| `rows registry`, `row registry key`, `row_keys registry`, `registry_names` | Read rows from the caller's composition lease, as immutable data. |
| `resolve seam`, `provide seam value`, `replace seam value` | Use or publish a named service. |
| `create_registry spec`, `run_hooks point context` | Define an extension point and dispatch its hooks. |
| `state`, `update_state value`, `put_record`, `record`, `records`, `delete_record` | Durable data; see [State and records](#state-and-records). |
| `notify message`, `notifications`, `notification_update`, `notification_clear` | Operator inbox entries owned by this plugin; see [Notifications](notifications.md). |
| `log type message`, `subscribe_log`, `subscribe DurableRecord handler`, `emit_event` | Logging and durable events; see [Logging](logging.md). |
| `service name body`, `defer cleanup`, `execution_budget` | Background work, cleanup, deadlines. |

> **Watch out:** The host is an opaque handle. `host/h` raises a fault, `loop` and `voice/runtime` are not resolvable seams, and a handle kept after its activation retires fails with `This plugin activation has retired.`. Resolve host services with `resolve` and keep nothing from a previous activation.

## State and records

`update_state` stores one durable value for the plugin and `state` reads it back; both default to workspace scope and take `^session` for state that belongs to one conversation:

```gene
(host .PluginHost:update_state {^facts ["likes tea"]})
(host .PluginHost:state)                           # {^facts ["likes tea"]}
(host .PluginHost:update_state {^step 2} ^session "s-1")
```

State survives restart; ordinary variables in the module do not. `put_record kind key value`, `delete_record`, `record` and `records kind` keep workspace-scoped keyed records instead. Records belong to the feature, not to the plugin id, so a replacement published under another id reads the same records. Read through them rather than caching a private copy.

`update_state` replaces the entire saved value. To change one field of a map, read it under the same state lock and write a copy with the field updated, for example `(host .PluginHost:update_state (state .assoc "books" next))`. Preserve other fields such as the next record ID. Test adding another record after an edit to catch an ID counter lost during the edit.

Inside a conversation, `current_session` from `src/plugin_api.gene` returns the calling session or nil; `current_workspace` and `current_manager` return the global objects described in [Objects](objects.md).

## Log and notify

`plugin_log` binds a logger that stamps the plugin id, so one plugin cannot write under another's name:

```gene
(import plugin_log ^from "src/plugin_api.gene")
(let log (plugin_log host))
(log "retrying the upstream call" ^level "warn" ^type "upstream/retry" ^data {^attempt 2})
```

The record is written as `plugin/<plugin id>/<type>`. `^level` defaults to `info` and `^type` to `log`. `host .PluginHost:notify` posts to the operator inbox with the plugin as publisher; it returns a result with an `ok` flag rather than raising, so report a failed notification separately from a successful save.

## Register from a session

`register_plugin id source` queues a plugin from response code. `source` is the quoted module or its text, for example an attachment:

```gene
(append_prompt "plugin" (register_plugin "line_counter" (attachment "plugin")))
(Outcome ^prompt "Read the publication result, then call count_lines.")
```

```text
<<<plugin END
(mod plugin
  (import Plugin PluginHost ^from "src/plugin_api.gene")
  ...)
END
```

The call validates the source, loads it, runs `init` under its descriptor budget and returns `{^id ^digest ^status "queued" ^boundary "turn"}`. Nothing is active yet. When the response finishes, the Harness commits the new desired state, activates the plugin and adds a `[N.plugins]` item to the next request. A turn that queued a plugin change cannot finish with `Outcome ^^done`: the Harness turns it into a continuation (with a `[N.plugin_notice]` item), so the model reads the result first. A cancelled turn drops its queued changes.

After the commit the plugin belongs to the workspace: every session can use it, and a restart loads it again from stored source.

Optional arguments: `^dependencies [mod ...]` for [helper modules](#helper-modules) and `^^replace` to take an id that is already used. Options are written in the call, `(register_plugin ^^replace "line_counter" source)`; a trailing map such as `{^^replace}` is one more positional argument and fails with `expects 2..2 argument(s), got 3`.

Check source before registering it. `(check_source text)` never raises, so test its `ok` or append it with `append_prompt`; wrapping it in `try` proves nothing. It reads the text without running it and returns `{^ok true ^forms N}`, or `{^ok false ^message ^line ^context}`: `line` is the stray or unclosed delimiter's line and `context` shows it with two lines either side. A long plugin written from memory is easy to unbalance, and the reader alone reports a stray `)` without a position.

## Read the publication result

`[N.plugins]` has one line per change: `id: state (revision R)`, then the source digest prefix and any error:

```text
[1.plugins]
line_counter: active (revision 1); sha256:328003bb97d6afec1
```

| State | Meaning |
| --- | --- |
| `active` | Activated; rows are live for new turns. |
| `quarantined` | Activation failed after the change; the error text follows. The plugin stays stored and visible but supplies nothing until a working source replaces it. |
| `pending` | Waiting for a requirement. |
| `disabled` | Disabled by `disable_plugin`. |
| `unchanged` | A stale change was refused. |

> **Watch out:** Two queued registrations of one new id in one turn commit the first and fail the second at the boundary: `line_counter: quarantined (revision ?); composition entry line_counter already exists`. Check the id against `plugin_states` first, or pass `^^replace` on the change that means to replace.

A plugin whose `init` or source check fails never queues: the `register_plugin` call raises, so the model can catch the message and repair the source in the same turn.

## Replace, disable and restore

An id that already exists needs `^^replace`; without it registration raises `composition entry X already exists`, or `profile plugin X already exists; use ^^replace` for a built-in id. The plugin functions are bound in every response:

| Function | Effect |
| --- | --- |
| `register_plugin id source ^dependencies ^replace` | Publish or replace a stored plugin. |
| `plugin_states` | The leased plugin list with a readiness report. |
| `inspect_plugin id` | One plugin's record: status, limits, source digest, declared `provides` and `requires`. |
| `enable_plugin id`, `disable_plugin id` | Toggle a stored or built-in plugin. |
| `restore_plugin id` | Remove a stored override of a built-in plugin and return to the profile default. |
| `plugin_history ...`, `revert_plugin ...` | See [History and revert](#history-and-revert). |

`enable_plugin`, `disable_plugin` and `restore_plugin` called from a response are queued like registration and answer `{^id ^status "queued" ^boundary "turn"}`. `restore_plugin` on an id with no profile default reports `plugin X has no profile default to restore` in the next `[N.plugins]`.

A replacement takes effect for new turns. A turn that is already running keeps the generation it started with, including its functions, docs and participants; the old activation's cleanup (`defer` callbacks, `deactivate`) runs after the last turn that uses it finishes.

## Allowed source

The module's top level is inert: it may contain only `import`, `import_impl`, `fn`, `type`, `impl`, `protocol`, `alias` and `enum`. Put executable code in functions. The rules and their errors:

| Rule | Error |
| --- | --- |
| The root form is `(mod plugin ...)`. | `register_plugin root source must name (mod plugin ...)` |
| Text source holds exactly one `mod` form. | `plugin source must contain exactly one mod form` |
| `(fn init ...)` is defined. | `generated module must define init` |
| Only the forms above at top level. | `generated module top level may not contain const; read (doc "harness/plugins") for inert declarations and imports` (the form name varies) |
| At most 262144 bytes. | `generated module exceeds 262144 bytes` |

> **Watch out:** `(const limit 10)` and `(let x 1)` at top level are rejected, even for a literal. Use a zero-argument function: `(fn limit [] 10)`.

## Imports and the plugin SDK

A plugin imports only the plugin SDK and the helper modules it supplies. The SDK is `src/plugin_api.gene`, `src/web/contract.gene`, and the files under `src/public/` listed in [plugin_sdk.gene](../../src/runtime/plugin_sdk.gene):

| Import | Provides |
| --- | --- |
| `src/plugin_api.gene` | `Plugin`, `PluginHost`, host protocols, error types, `current_workspace`, `current_manager`, `current_session`, `plugin_log`. |
| `src/public/response.gene` | `append_prompt`, `show_card`. |
| `src/public/documentation.gene` | `contribute_doc`, `contribute_text_doc`. |
| `src/public/provider.gene`, `model_content.gene`, `model_text.gene`, `provider_payloads.gene`, `image_contract.gene` | Provider and image adapter helpers. |
| `src/public/history_policy.gene`, `text.gene`, `patch_gate.gene`, `speech_engines.gene`, ... | Other shared helpers; the manifest lists the rest. |

Standard-library imports such as `(import $str/[join])` need no path. Any other path fails registration:

```text
generated import is outside its dependency closure: src/runtime/composition.gene
```

`Outcome`, `append_prompt`, `attachment` and `discover` are bound by the Harness in response code; a plugin module imports `append_prompt` from `src/public/response.gene` when it needs it.

## Helper modules

A plugin can split into helper modules by passing each as one quoted `mod` form in `^dependencies` and importing it by digest path `./<64 hex>.gene`. The hex is the SHA-256 of the exact node's `$to_str`:

```gene
(let dependency
  (quote (mod numbers
    (fn double [value] (* value 2)))))
(let import_path ($to_str "./" ($crypto/sha256 ($to_str dependency)) ".gene"))
(let plugin
  `(mod plugin
    (import Plugin PluginHost ^from "src/plugin_api.gene")
    (import double ^from %import_path)
    (fn init [descriptor]
      (Plugin ^id "double_numbers"
        ^activate (fn [host]
          (host .PluginHost:contribute "functions"
            {^name "double_number" ^doc "Double a number." ^fn double}))))))
(append_prompt "plugin" (register_plugin "double_numbers" plugin ^dependencies [dependency]))
```

A helper needs no `init` and may import other helpers by their digest paths; supply the whole closure. To package a file, read it with `($read_one ($fs/read_text "numbers.gene"))` and pass the node; a file of separate top-level declarations must first be wrapped in one `mod` node.

> **Watch out:** Hashing the file's bytes gives a different path, because the reader expands source shorthand. Hash `($to_str node)` of the node you pass. The Harness stores helpers without reader locations and also keeps the exact spelling when the importer names it.

Keep the human-editable source and the publishing script in the workspace, so a new digest can be derived after each edit.

## Interface version

Plugin source requires the exact interface `gene-harness/PluginHost:3` with `gene-harness/Plugin:3`; new source gets it by default. State it explicitly with module metadata:

```gene
(mod plugin @interfaces {^core "gene-harness/PluginHost:3"}
  (import Plugin PluginHost ^from "src/plugin_api.gene")
  (fn init [descriptor]
    (Plugin ^id "example" ^activate (fn [host] nil))))
```

`descriptor/core_interface` carries the selected version. Each value is one exact version, never a list. A stored entry that requires another version is reported as an error, with `unsupported interface core: requires gene-harness/PluginHost:2; this host provides ["gene-harness/PluginHost:3"]`, and loads again only after it is registered again with current source.

## Limits and budgets

Descriptor evaluation (`init`) is limited to 2 seconds and 64 MiB. Callbacks run under the host's response budget (600 seconds and 1024 MiB by default). `inspect_plugin` shows both as `descriptor_limits` and `callback_limits`. A callback that needs its deadline reads it:

```gene
(host .PluginHost:execution_budget)  # response and callback deadlines, remaining time, memory
```

Deadlines count from `$os/monotonic_ms` and cannot be extended. A provider, hook or participant row is bounded the same way as any other callback.

## History and revert

Every commit keeps a complete entry: source and dependency digests, interfaces, limits, enabled state and the origin of the change. `plugin_history` lists them and `revert_plugin` restores one:

```gene
(plugin_history "line_counter")
(plugin_history "line_counter" ^limit 20 ^before 12 ^page true)
(revert_plugin "line_counter" 12 ^expected 20)
```

`^page true` returns `{^revision ^history ^next_before}` even when a filtered page is empty. In `revert_plugin`, 12 names the historical composition that holds the version and `^expected` is the current revision, which is required. Reverting creates a new revision; it keeps the plugin's data and its current enabled state and does not prove that older code reads newer data. A stale `^expected` fails with `composition changed: expected revision 12, current 20; inspect history again`. In a response the revert is queued like registration. `restore_plugin` is different: it returns a built-in to its profile default.

## Development sessions

Each stored plugin remembers where it came from: `created_in` is the session (and turn) that first registered it and `source_origin` is where the current source came from. The kind is `model`, `command`, `operator` or `direct`:

```gene
{^id "line_counter"
 ^created_in {^session "s-a" ^turn "3"}
 ^source_origin {^kind "command" ^session "s-b"}}
```

A replacement keeps `created_in` and records its own `source_origin`; a revert restores the chosen version's origin; enable and disable change neither. Manager edits and direct scripts have no conversation and record `operator` or `direct` without a session. Missing attribution stays unknown. The plugin catalog shows both as `development` with the session title when the session still exists.

## The plugin manager

The plugin manager is host-owned: open **Plugins** in the control bar or visit `/plugins`. It stays available when `plugin_admin`, the sidebar or a workspace view is disabled. Search by plugin or capability and select a row to see its source, enabled state, status, declared capabilities, observed contributions, requirements with their current providers, dependents, the retained dependency closure, execution limits and development sessions.

Declared and observed are separate: a missing declaration is unknown, not empty. Observations from another host build are labeled historical, and a disabled plugin keeps its last observations. Links to **Created in** and **Current source from** open that conversation in the same tab and change nothing. A missing conversation shows `Session unavailable` with its id, and a built-in without an override shows `Built-in; no workspace source`.

## Review and apply changes

Checkboxes, **Add plugin**, **Replace source**, **Restore default** and version reverts add operations to a draft that lives in the browser tab. Nothing changes until you apply:

```text
Edit draft → Validate changes → review → Apply changes → inspect result
```

Validation reports predicted dependencies, conflicts and affected consumers. It does not disable dependents by itself; you can add them to the draft, which requires validating again. Applying activates every entry in the draft anew, requires every enabled entry to be accepted and the readiness policy to pass, and only then commits and publishes the set. A failed apply publishes nothing, disposes the candidate instances and keeps the old composition. External effects of initialization cannot be rolled back.

Anything that changes the composition, host, profile or configuration invalidates a validated draft: refresh, rebase, validate again. A finished plan has a durable result and is never applied twice. **Allow a degraded workspace for repair** accepts unmet requirements but still rejects activation failures.

**Read descriptor safely** loads the module with no outward grants, never calls `activate` and never retries with wider grants; an `init` that needs I/O stays unverified. It is not a trial activation and not a security boundary. History offers **Pin as known-good** to mark a revision you used successfully; this is your judgment, separate from the recorded readiness check.

Model changes skip the operator review: `register_plugin` and its siblings commit before they activate, and a failed activation quarantines the plugin.

## Repair a workspace

If a plugin keeps the workspace from starting, the supervisor starts it in recovery once. Recovery opens composition metadata without loading plugins, application streams or execution controllers; it refuses rounds, scheduled work and plugin actions. Review the inventory, stage repairs, validate, choose **Save repair** and then **Retry normal startup**.

```text
gene-harness --workspace DIR --recovery
gene-harness --workspace DIR doctor
gene-harness --workspace DIR enable ID
gene-harness --workspace DIR disable ID
gene-harness --workspace DIR restore ID
gene-harness --workspace DIR plugins --offline
gene-harness --workspace DIR history [ID] --limit 50 --before N
gene-harness --workspace DIR revert ID --revision N --expected-revision CURRENT
gene-harness --workspace DIR revert ID --revision N --offline
```

`doctor`, `enable`, `disable` and `restore` repair desired state without activating anything. With the host stopped, `--offline` reads `plugins` and `history` and runs `revert` under the exclusive workspace lock; offline reversion checks stored entries and every source blob without running historical code. Without `--offline` these commands talk to the running host. A quarantined entry stays durable and visible to every repair command.
