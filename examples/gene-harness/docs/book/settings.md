# Settings

This chapter explains the Settings screen and the settings behind it: how values are grouped, which are per workspace and which are shared across workspaces, where they are stored, when a change takes effect, and how a plugin adds its own setting, group or screen section. After it you can change any setting from the browser or from Gene code and know what a save does.

Settings is one screen with a sidebar of groups. It is the built-in `settings` plugin and owns only presentation: drafts, search and shortcut recording. Validation, inheritance, persistence and revisions belong to host operations on the `workspace` and `manager` objects, so a save from the screen, from Gene code or from another tab behaves the same way. Disabling the `settings` plugin removes the screen and leaves every definition and object message in place.

## Read and change settings from code

```gene
(workspace .settings ^group "Triggers")        # {^settings [view ...] ^digest ...}
(workspace .setting "turn_limit")              # one view
(workspace .set_settings {^turn_limit 40 ^trigger_turn_limit 8} ^reset ["question_timeout_ms"] ^expected digest)
(workspace .reset_setting "turn_limit")        # inherit the shared value or the default
(manager .settings)                            # shared defaults and settings.gene's digest
(manager .set_setting "turn_limit" 40 ^expected digest)
(manager .reset_setting "turn_limit")
```

A setting view has `key`, `label`, `doc`, `group`, `type`, `applies`, `scopes`, `default`, `stored`, `shared`, `inherited`, `value` and `source`. `source` is `launch` (a `--provider`, `--model` or `--effort` flag), `workspace`, `shared` or `default`. Reads return the digest of the file they read.

Pass that digest back as `^expected`. A stale digest fails with `revision_conflict` (`Workspace settings changed. Read them again before saving.`) and saves nothing. A batch with one invalid value, an unknown key (`Unknown setting NAME.`) or a key that belongs to another store also saves nothing, and a key cannot be set and reset in the same save. See [Objects](objects.md) for the `workspace` and `manager` objects.

> **Why:** `set_settings` is the only workspace write path (single saves, resets, the model editor and shortcut edits all use it), so every writer meets the same validation and digest check.

## The Settings screen

Open **Settings** from the View picker. It is always listed, even when optional views are off. The sidebar lists groups; each group with at least one active setting appears, plus any group a plugin contributes. Groups sort by `order`, then label, then name:

| Group | Order | From |
| --- | --- | --- |
| General | 10 | built in (limits, timeouts, logging, response budget) |
| Models | 20 | built in (provider, model, effort, context window) |
| Providers | 30 | models plugin: connection state and **Refresh connections** |
| Appearance | 40 | built in; saved per browser, not per workspace |
| Keyboard Shortcuts | 50 | built in |
| Voice | 60 | voice plugin |
| Decisions | 70 | decisions plugin |

Triggers, Images, Delegation and Computer follow from the settings that name them. Editors are generated from each definition's `type`, `choices` and `min`. The **Workspace** / **Shared** switch at the top picks the scope (next section). The Providers group links to the Models page for sign-in, accounts and endpoints ([Providers](providers.md)); Refresh checks connections and model lists and sends no inference request.

## Workspace and shared scopes

| Values | Store |
| --- | --- |
| Workspace overrides | `<workspace>/.gene-harness/config.gene` |
| Shared generic defaults | `<manager root>/.gene-harness/settings.gene` |
| Shared model default, endpoints and presets | `<manager root>/.gene-harness/models.gene` |
| Theme, provider sign-in and other domains | their own files |

A value resolves from the workspace value, then the shared value where the definition allows it, then the definition default. Presence decides, so `false`, `0`, `""` and `{}` are real values and stop inheritance. A new workspace starts with an empty `config.gene`; a value stays an override, even one equal to the default, until you reset it. Provider, model and effort use the model selection order instead ([Providers](providers.md)).

Only these keys have a shared scope: `turn_limit`, `check_ins`, `check_in_turns`, `trigger_turn_limit`, `trigger_timeout_ms` and `question_timeout_ms`. Everything else, including `keyboard_bindings`, `trigger_concurrency` and `response_budget`, is workspace only; asking for a shared value fails with `KEY has no shared value; it is a workspace setting.`

Each save writes exactly one store and checks that store's digest. Shared writes hold `settings.lock` across the read, digest check and atomic write, so two hosts cannot overwrite each other, and they work without a running manager. The manager root is the host's `--root`, then `GENE_HARNESS_ROOT`, then `~/.gene-harness-root`; a manager workspace uses itself ([Workspace manager](manager.md)).

Every consumer reads the files when it uses a value, so a shared edit reaches each workspace's next applicable round with no restart. A round that has started keeps the limits and deadlines it was admitted with.

## When a change applies

Each definition has `applies`:

| `applies` | A saved value takes effect |
| --- | --- |
| `immediate` | at once (log levels, shortcuts) |
| `next_round` | from the next round (limits, model, timeouts) |
| `restart` | after the host restarts |

For `restart` settings the view also reports `active`, the value the running feature started with, and `pending_restart` when the saved value differs. A feature that has not started reports `active_known false` and no comparison. `response_budget` sets plugin admission limits at startup, so new evaluations see it at once and plugin budgets after a restart.

After each committed save the host publishes `settings/changed` with the scope, digest and keys. Open Settings screens refresh clean fields and keep unsaved drafts with the revision they were read at. A web host also watches `settings.gene` once a second so a screen notices another host's edit; execution never waits for that watch.

## Models group

The Models group shows what the next round would use and why (`(workspace .model_selection)`). In Workspace scope its editor saves provider, model and effort in one batch, so a mismatched pair cannot be stored (`A workspace model needs its provider; save them together.`). Choosing a provider alone means "its default model". Saving with the selection unchanged leaves provider and model as stored; only **Follow the selection order** and **Use inherited selection** remove them. Changing the model refreshes the effort choices before saving. In Shared scope the editor saves the default in `models.gene` through `(manager .set_default_model selection digest)`. Installing a provider or refreshing the catalog never changes a saved selection.

## Keyboard shortcuts

Shortcuts are workspace only. The tab lists each action's label, chord, default, context, owning plugin and conflicts, with search and a customized-only filter.

**Record** opens a field that takes the next key chord instead of text; Save stores it, Cancel leaves the binding alone. Chords are stored as event codes (`Ctrl+Shift+KeyK`) and shown in platform notation. Conflicting bindings in overlapping contexts are listed with a button to clear the other action; nothing is cleared for you. **Clear** stores an unbound override and **Restore default** removes the override. The browser or system keeps some combinations (⌘Q, Ctrl+W, Alt+F4); the recorder never sees them.

```gene
(let keys workspace/.keyboard)
(workspace .bind_key "view/toggle" "Ctrl+Shift+KeyK" ^expected keys/digest)
(workspace .clear_key "view/toggle" ^expected keys/digest)
(workspace .restore_key "view/toggle" ^expected keys/digest)
```

Each call takes the digest it read and changes one action's entry, so two editors get a revision conflict instead of losing each other's overrides. Overrides live in the `keyboard_bindings` setting and survive disabling the owning plugin. A plugin adds an action with a `keyboard_actions` row (`id`, `label`, `doc`, `context`, `default`).

## Add a setting from a plugin

Contribute a `settings` row. Its group appears in the sidebar and its editor is generated:

```gene
(host .PluginHost:contribute "settings"
  {^key "deploys/retries" ^label "Retries" ^group "Deploys"
   ^doc "How many times a deploy is retried."
   ^type "int" ^default 3 ^min 1 ^applies "next_round"
   ^scopes ["workspace" "shared"]
   ^validate (fn [value] (if (> value 9) (fail (Error ^_msg "too high"))))})
```

| Field | Meaning |
| --- | --- |
| `key`, `label`, `group`, `doc` | non-empty strings; prefix the key with your plugin name to avoid collisions |
| `type` | `int`, `str`, `bool`, `map` or `any`; saves check it |
| `default` | the value used when nothing is stored |
| `applies` | `immediate`, `next_round` or `restart` |
| `min` | lower bound for an `int` |
| `validate` | callback that raises to reject; the save fails with `Setting KEY was rejected: <reason>` |
| `choices` | names a `setting_choices` source that offers values |
| `scopes` | `["workspace"]` by default; add `"shared"` for a shared default (every setting keeps the workspace scope) |

When the plugin is removed its definitions, group rows and sections go with it. Stored values are never deleted, so re-enabling the plugin brings them back.

### Choice sources

A `setting_choices` row has a `name`, a `choices` callback and an optional `closed` flag. The callback gets `{^key ^values ^scope}`, where `values` are the complete values for that scope with drafts laid over them, and returns options:

```gene
(host .PluginHost:contribute "setting_choices"
  {^name "regions" ^!closed
   ^choices (fn [context]
     {^options [{^value "eu" ^label "Europe" ^available true ^reason nil}]
      ^complete true ^reason nil})})
```

A closed, complete source rejects a value it does not offer. An open source, or an incomplete or failed one, only suggests: the value is saved as typed. A saved value that disappears from the options stays visible with its reason. Evaluation reads cached data and never signs in or refreshes. Built-in sources are `models` and `efforts` (models plugin; `efforts` is closed when the catalog describes the model) and `voices` (voice plugin). Inspect one with `(workspace .setting_choices "effort" ^values {^provider "anthropic" ^model "claude-opus-5-5"})`.

## Add a group or a screen section

A `settings_groups` row adds a label, `order` (an integer), `doc` or a custom `section`, and can create a destination with no ordinary settings:

```gene
(host .PluginHost:contribute "settings_groups"
  {^name "Deploys" ^order 70 ^doc "Where releases go." ^section "deploy_settings"})
(host .PluginHost:contribute "web_components"
  {^name "deploy_settings" ^slot "settings_section"
   ^actions ["deploy_refresh"] ^render (fn [context] `(p "Deploy targets"))})
```

Settings renders the section inside its group and admits its `actions` as its own, using the ordinary view-action contract ([UI](ui.md)). The section's tree is validated on its own and then as part of the whole screen, which catches a reused `key`. A section whose plugin is disabled, whose render fails or whose tree breaks the contract explains that inside its group (`This section could not be shown: …`) and leaves the rest working. `(workspace .settings_groups)` lists the sidebar rows in display order.

## Built-in settings

| Key | Type, default | Applies | Scope |
| --- | --- | --- | --- |
| `provider`, `model` | str, empty | next_round | workspace |
| `effort` | str, `auto` | next_round | workspace |
| `context_window` | int, none (tokens, cap on the model window) | next_round | workspace |
| `provider_timeout_ms` | int, 600000 | next_round | workspace |
| `log_level` | str, `info` (`error`, `warn`, `info`, `debug`, `trace`) | immediate | workspace |
| `log_levels` | map, `{}` (family to level, e.g. `{^model "debug"}`) | immediate | workspace |
| `response_budget` | map, `{^timeout_ms 600000 ^max_memory_mb 1024}` | next_round | workspace |
| `turn_limit` | int, 24 | next_round | shared |
| `check_ins` | bool, true | next_round | shared |
| `check_in_turns` | int, 10 | next_round | shared |
| `decisions` | map, none | next_round | workspace |
| `trigger_turn_limit` | int, 12 | next_round | shared |
| `trigger_timeout_ms` | int, 300000 | next_round | shared |
| `question_timeout_ms` | int, 86400000 | next_round | shared |
| `trigger_concurrency` | int, 2 | restart | workspace |
| `trigger_occurrence_keep` | int, 256 | restart | workspace |
| `idle_timeout_ms` | int, 600000 | restart | workspace |
| `body_gc_interval_ms` | int, 60000 | restart | workspace |
| `computer`, `voice`, `image`, `delegation` | map, none | restart (`computer`), next_round (others) | workspace |
| `keyboard_bindings` | map, `{}` | immediate | workspace |

`log_level` and `log_levels` filter the structured log; a family override wins for its types ([Logging](logging.md)). Effort accepts the portable levels `auto`, `none`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max`, or a level the model advertises; anything else fails with `Effort must be one of …, or a level the model advertises.` Other plugins' chapters describe the map settings.
