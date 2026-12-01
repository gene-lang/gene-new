# Contribution registries

This chapter lists every registry a plugin can contribute rows to, the shape of each row, and the rules that apply to all of them: ownership, ordering, seams and snapshot leases. After it you can pick the registry for a capability, write its row, and know when the row becomes visible and when it disappears.

A registry is a named table of rows. A plugin adds a row from `activate` with `(host .PluginHost:contribute "registry" row)`; the row is owned by that plugin and leaves with its activation. Writing the plugin around the rows is in [Plugins](plugins.md). Turn callbacks and Outcome fields are in [Participants](participants.md); search over rows is in [Discovery](discovery.md).

## Contribute a row

`contribute` validates the row against the registry's schema, records the owner, and returns the row id. Every row may also carry the discovery fields `^summary` (Str), `^tags` ([Str]) and `^docs` ([chapter id]).

```gene
(host .PluginHost:contribute "functions"
  {^name "count_lines" ^doc "Count the nonempty lines of a string."
   ^tags ["lines" "text"] ^docs ["line_counter/usage"] ^fn count_lines})
```

Registries with `unique` keys (nearly all of them) reject a second row with the same key:

```text
registry functions key count_lines already exists
```

`replace_contribution` takes the key over instead; the previous owner's row is removed:

```gene
(host .PluginHost:replace_contribution "functions" {^name "count_lines" ^doc "..." ^fn better})
```

> **Watch out:** An unknown registry fails with `registry X is not defined`. A plugin that contributes to another plugin's registry lists it in `^requires [{^registry "name"}]`, so activation waits until the registry exists.

## Catalog

The host defines these registries. The row field names are the ones the validators check.

| Registry | Row (required fields first) | Section |
| --- | --- | --- |
| `functions` | `name doc fn` | [Functions and commands](#functions-and-commands) |
| `commands` | `name doc run`; `usage`, `raw_input` | same |
| `input_modes` | `name label hint submit_label prompt classify run close` | same |
| `docs` | `name` and one of `text` or `path` | [Docs and prompt](#docs-and-prompt) |
| `prompt` | `name` and one of `text` or `render` | same |
| `hooks`, `hook_points` | `point name run`; `name dispatch` | [Hooks](#hooks) |
| `providers`, `image_generators` | `name doc configure prepare send` | [Providers](#providers-and-engines) |
| `speech_recognizers`, `speech_synthesizers`, `decision_engines`, `channel_transports` | engine callbacks | same |
| `web_components`, `browser_clients`, `ui_actions`, `ui_links`, `ui_defaults`, `themes`, `icons` | UI rows | [UI rows](#ui-rows) |
| `settings`, `settings_groups`, `setting_choices`, `keyboard_actions` | configuration rows | [Settings and keyboard rows](#settings-and-keyboard-rows) |
| `http_routes`, `interactions`, `recall_sources`, `event_types` | runtime rows | [Runtime rows](#runtime-rows) |
| `seams`, `feature_slots`, `services`, `subscriptions` | wiring rows | [Seams](#seams), [Own a feature](#own-a-feature) |
| `turn_participants`, `outcome_extensions`, `initiators`, `round_lifecycle` | turn rows | [Participants](participants.md) |

`(host .PluginHost:registry_names)` lists every registry in the caller's composition, including those other plugins created.

## Functions and commands

A `functions` row binds a callable by name in response code, `/run` and the REPL. A `commands` row adds an operator slash command; an `input_modes` row backs a command that enters a mode.

```gene
(host .PluginHost:contribute "functions"
  {^name "double_number" ^doc "Double a number." ^fn (fn [n : Int] (* n 2))})

(host .PluginHost:contribute "commands"
  {^name "ping" ^usage "/ping" ^doc "Reply with pong."
   ^run (fn [ctx] (CommandResult ^display "pong"))})
```

- A function row needs a nonempty `name`, a `doc` and a callable `fn`. Its signature is captured for discovery. `discover` and `doc` are reserved for the host, as are `workspace`, `manager` and `session`; `set_appearance` is reserved for `core`.
- A command row needs `name`, `doc` and `run`, which takes a `CommandContext` (`session`, `raw`, `id`, `output`, `snapshot`) and returns a `CommandResult` or a value. `raw` is the text after the command name. The names `sh` and `repl` belong to the `shell` and `repl` plugins, `help`, `run` and `view` to `core_commands`, and `cancel`, `stop`, `restart` and `theme` to the host; contributing one of them fails with `registry commands key sh is reserved by shell`.
- A command returns `(CommandResult ^display "..." ^mode "name")` to enter an input mode; the mode's `input_modes` row has non-empty `label`, `hint`, `submit_label` and `prompt` strings and callable `classify`, `run` and `close`. The built-in `repl` and `shell` plugins are the references; the mode lifecycle is in [Operator input](operator_input.md).

> **Watch out:** `a function row requires name, doc and a callable fn`, `a command row requires name doc run`: a missing field is reported with all required names, not the one you left out.

## Docs and prompt

A `docs` row publishes a chapter that `(doc "name")` loads and `discover` indexes. A `prompt` row adds a section to the instructions every request carries.

```gene
(host .PluginHost:contribute "docs"
  {^name "line_counter/usage" ^summary "Counting nonempty lines of text."
   ^tags ["lines" "text"] ^text "Call (count_lines text)."})

(host .PluginHost:contribute "prompt"
  {^name "line_counter" ^text "Use count_lines before reporting file sizes."})
```

A docs row has exactly one of `text` (the body) or `path` (a file read on demand); `a docs row requires name and exactly one of text or path`. Built-in plugins register their chapters with `contribute_doc host name summary path ^tags ^docs` and `contribute_text_doc host name summary text` from `src/public/documentation.gene`; [Discovery](discovery.md) covers how chapters are found and loaded.

A prompt row has `name` and exactly one of `text` or a callable `render`; `a prompt row requires name and exactly one of text or callable render`. A renderer takes `{^workspace_root}` and the session record. Prompt rows are ordered and not unique. Keep them to short orientation and put manuals in docs rows, so retirement withdraws guidance with the capability.

## Hooks

A hook is an ordered listener at a named point. Contribute the point to `hook_points` first, then the hook:

```gene
(host .PluginHost:contribute "hook_points" {^name "review/finished"})
(host .PluginHost:contribute "hooks"
  {^point "review/finished" ^name "audit" ^run (fn [context] {^seen true})})
(host .PluginHost:run_hooks "review/finished" {^id "r-1"})   # [{^seen true}]
```

`run_hooks point context` calls the listeners in registry order with an immutable context and returns an immutable list of results; a failing listener aborts the dispatch. A hook row's key is `point/name`, and a point that does not exist fails with `hook point X is not available`. A hook point has `dispatch` `"collect"` (the default, used by `run_hooks`) or `"coordinator"`, which the host dispatches itself; `run_hooks` refuses those with `hook point X requires its host coordinator`.

The host has two coordinator points:

| Point | `run` signature | Returns |
| --- | --- | --- |
| `request/prepare` | `[context next]`; context has `items`, `session`, `round_turn`, `limit`, `continuation_mode` (`manual`, `automatic`, `checked`) | The context, usually `(next (context .assoc "items" items))`. Not calling `next` decides; calling it twice is diagnosed. |
| `history/compact` | `[context]`; context has `session`, `round`, `turn`, `window_tokens`, `instructions`, `messages` | A policy map or nil to defer to the next listener. |

A failing or timed-out coordinator hook is skipped with a `trace` record. A history policy needs `trigger_bytes > target_bytes > 0` and may add `retain_rounds` (round ids, default `[]`), `elide_assistant` (Bool, default true) and `summary_instructions` (nonempty text); an invalid policy is diagnosed and skipped. The built-in `budget_advisory` and `history_basic` plugins are the references.

## Providers and engines

Providers and engines are rows with callbacks. The host calls only the callbacks the row declares, each under its contributor's budget.

| Registry | Required | Optional |
| --- | --- | --- |
| `providers` | `name doc configure prepare send` | `connection models capabilities media_recording auto` |
| `image_generators` | the provider fields plus `available capabilities` | `auto` |
| `speech_recognizers` | `name available open close` and `transcribe` (mode `"segments"`) or `stream` (mode `"stream"`); `mode` | `auto` |
| `speech_synthesizers` | `name available open close synthesize streaming` (Bool) | `auto` |
| `decision_engines` | `name` (lowercase), `doc available open close decide limits` | `auto` |
| `channel_transports` | `name state` (callable) | `render send remove reconcile lookup verify_account verify_route settings pace_ms` |

```gene
(host .PluginHost:contribute "providers"
  {^name "offline" ^doc "Complete a round without a model call."
   ^capabilities (fn [settings] {^image_input "no" ^image_output "no"})
   ^configure (fn [model, effort, timeout] {^model "offline" ^effort "none" ^timeout_ms timeout})
   ^prepare (fn [call] {})
   ^send (fn [prepared] {^text "(Outcome ^^done ^reply \"ok\")"})})
```

`auto` is an integer rank for automatic selection. A provider row with `available` fails with `Provider available was replaced by connection; connection probes are cached outside turns.`; `media_recording` is `"inventory"` or `"omit"`. The adapters' contracts are in [Providers](providers.md), [Media](media.md) (image generators), [Voice](voice.md), [Decisions](decisions.md) and [Channels](channels.md).

## UI rows

| Registry | Row | Owner chapter |
| --- | --- | --- |
| `web_components` | `name slot` and exactly one of `view` (quoted UI) or `render`; `view_state`, `actions`, `title` | [Web components](web_components.md) |
| `browser_clients` | `name asset`; `title style scope` (`"page"` or `"view"`) | [Web client](web_client.md) |
| `ui_actions`, `ui_links` | same as `functions`: `name doc fn` | [Web components](web_components.md) |
| `ui_defaults` | `name` (`"default"`) with `layout default_view panel side width tokens`; only the workspace manager contributes it | [Manager](manager.md) |
| `themes` | `name`; `title doc extends tokens {^shared ^light ^dark}` | [Theming](theming.md) |
| `icons` | `name` (kebab-case) `svg` (at most 64 KiB) | [Theming](theming.md) |

```gene
(host .PluginHost:contribute "web_components"
  {^name "voice_engines" ^slot "settings_section" ^render (fn [context] (voice_section host))})
```

`web_components` rows are ordered; `theme` is reserved for `core`. The names `discover`, `doc`, `workspace`, `manager` and `session` are reserved in `ui_actions` and `ui_links` as in `functions`.

## Settings and keyboard rows

```gene
(host .PluginHost:contribute "settings_groups"
  {^name "Voice" ^order 60 ^section "voice_engines" ^doc "Speech engines for spoken prompts."})
(host .PluginHost:contribute "setting_choices"
  {^name "voices" ^!closed ^choices (fn [context] ["alloy" "nova"])})
```

| Registry | Row |
| --- | --- |
| `settings` | `key label group doc type applies`; `type` is `int str bool map any`, `applies` is `immediate next_round restart`; optional `default min validate choices scopes` (`"workspace"` always, `"shared"` optionally) |
| `settings_groups` | `name`; `label order doc section` |
| `setting_choices` | `name choices` (callable); `closed` (Bool) |
| `keyboard_actions` | `id label doc context default` (chord such as `Ctrl+Shift+KeyK`, or `""`) |

The Settings screen, scopes and chords are in [Settings](settings.md).

## Runtime rows

```gene
(host .PluginHost:contribute "http_routes"
  {^name "status" ^kind "owner" ^methods ["GET"] ^path "/status"
   ^handle (fn [request] {^status 200 ^body {^ok true}})})
```

| Registry | Row |
| --- | --- |
| `http_routes` | `name kind methods path handle`. `kind "owner"` routes run after browser admission under `/api/vN/p/<plugin><path>`; `"callback"` routes run before it under `/callback/<plugin><path>` and must verify their own protocol (a signature or OAuth state). `methods` is a nonempty list of `GET POST PUT PATCH DELETE`; `path` is empty or starts with `/`. The handler takes `{^method ^path ^subpath ^params ^headers ^body}` and returns `{^status ^body}`. |
| `interactions` | `name validate_request validate_reply`; optional `render` for a question kind that draws its own view; see [Cards](cards.md) |
| `recall_sources` | `prefix recall`; `recall [session id]` answers ids that start with the prefix (the image plugin uses `"image."`) |
| `event_types` | `name version ignorable origin owner`, optional `schema`. A plugin's rows have `origin "plugin"` and its own id as `owner`; the owner may emit them with `emit_event`. |

An unrecognized route kind or method fails at contribution: `an http route requires name, kind owner|callback, a path starting with / (or empty) and a callable handle`.

## Ordering and ownership

Ordered registries (`hooks`, `prompt`, `web_components`, `browser_clients`, and the turn registries) keep rows sorted by priority, configured order, owner id and row id. A plugin cannot set a priority through `contribute`, so its rows sort by owner id, then by row id (a text comparison, so not numerically). Turn participants add their own `^priority` field and sort by that, then name; see [Participants](participants.md).

Every row records its owner. These rules follow:

- Rows leave when the owner's activation retires, in reverse contribution order, even when activation failed part way: a failed plugin leaves no rows behind.
- A registry can reserve keys for an owner. Contributing one fails with `registry X key K is reserved by OWNER` (`the host` when the owner is empty).
- A registry created with `^^same_owner` rejects a key held by another owner: `registry X key K is owned by OWNER`.
- A row's callables are supervised: they run under the contributor's budget and activation. A retained callable stops working after its activation retires.

## Snapshot leases

Readers see a leased snapshot of every registry, not the live tables. A turn takes a lease when it starts and reads rows, functions, docs and participants from it until it ends. A replacement publishes a new snapshot for later turns; the old one lives until its last lease is released, then its rows are cleaned up.

```gene
(host .PluginHost:rows "functions")             # immutable rows from the caller's lease
(host .PluginHost:row "docs" "line_counter/usage")
(host .PluginHost:row_keys "docs")
```

So a response never sees a function change under it, and a plugin disabled during a turn still serves that turn. `rows` and `row` return immutable views; callables keep their identity but stop working when their activation has retired. Contributions queued from a response or `/run` take effect when the turn commits ([Plugins](plugins.md)).

## Seams

A seam is a named service one plugin or the host publishes and others resolve:

```gene
(host .PluginHost:provide "reviews/store" store)     # publish
(let store (host .PluginHost:resolve "reviews/store"))
(host .PluginHost:replace "reviews/store" other)     # explicit swap
```

`provide` never shadows: a bound seam fails with `seam X already bound; replace it explicitly`. `replace` needs a bound seam (`seam X is not bound; provide it first`), and the seam stays bound during the swap, so dependents do not restart. `resolve` of an unbound seam fails with `no provider for seam X`. Declare a dependency with `^requires ["reviews/store"]` and the plugin waits for the seam. Seam rows hold `name` and `value`; a resolved host service is bound to the resolving activation.

## Host service seams

The host publishes these seams. Each returns an opaque handle that belongs to the resolving activation and stops working when it retires; collections it returns are immutable. The operations are in the generated reference under the protocol name.

| Seam | Protocol | Use |
| --- | --- | --- |
| `media/host` | `MediaHost` | List, show, import and store media; showing needs an open turn in the same workspace. |
| `admission/host` | `AdmissionHost` | Create sessions and submit rounds through the caller's own `initiators` row. A retried request id returns its recorded receipt. |
| `channels/host` | `ChannelHost` | Channel accounts, receipts and health for transport plugins. |
| `sessions/host` | `SessionHost` | Read-only session record and loaded round. |
| `decisions/host` | `DecisionHost` | Quick decisions among options. |
| `voice/host` | `VoiceHost` | Spoken-reply policy and cleanup. |
| `ui/host` | `UiHost` | UI settings, previews, validation and action receipts. |
| `workspaces/host` | `WorkspaceHost` | List and operate workspaces; manager host only. |
| `computer/host` | `ComputerHost` | Computer-use targets, observation and actions. |
| `operator/host` | `OperatorHost` | Run admitted commands and input modes. A bare `CommandContext` does not authorize execution. |
| `plugins/host` | `CompositionHost` | Register, enable, restore, inspect and revert plugins. |
| `notifications/host` | `NotificationHost` | Read the whole operator inbox; `post` and `update` write as `"operator"`. |
| `models/host` | `ModelsHost` | The models catalog and login flows. |
| `image/runtime` | `ImageHost` | Image runs for image workflows and generators. |
| `delegations/runtime` | `DelegationHost` | Stage, inspect, cancel and continue child tasks. |
| `ui/state_lock`, `ui/context` | functions | `(lock key body)` serializes a view's state updates; `(context session state)` builds view context. |
| `models/catalog`, `models/page` | provided by the `models` plugin | Cached model metadata for the web host. |

`loop` and `voice/runtime` are not resolvable by plugins. `current_workspace`, `current_manager` and `current_session` give the global objects ([Objects](objects.md)).

## Define a registry

`create_registry` makes an extension point owned by the calling plugin:

```gene
(host .PluginHost:create_registry
  {^name "reviewers" ^^unique ^^ordered ^key "name" ^callbacks ["run"]
   ^schema (fn [row] row)
   ^on_remove (fn [owner_context, row] nil)})
```

| Spec field | Meaning |
| --- | --- |
| `name` | Required, nonempty, not starting with `$`. |
| `unique`, `ordered`, `same_owner` | Booleans. |
| `key` | A field name (default `"name"`) or a callable that returns the logical key. |
| `schema` | Callable that validates and returns the row. |
| `callbacks` | Fields whose callable values are supervised. |
| `signature` | A callback field whose original signature is kept as row metadata. |
| `reserved` | Map of logical key to its only allowed contributor; an empty owner reserves it for the host. |
| `prepare` | `(fn [owner row])` adapter that runs after the schema. |
| `on_remove` | `(fn [owner_context row])` cleanup. |

An unknown field fails with `unknown registry spec field X`. Schemas, key functions and callbacks run under the registry owner's budget; each contributed callback runs under its contributor's. A contributor writes `^requires [{^registry "reviewers"}]`, a consumer of one row `^requires [["reviewers" "main"]]`; both may be installed before the provider and stay pending until it exists. The registry and its rows are removed when the owner's activation retires.

## Own a feature

A plugin can hold a whole feature: the built-in `triggers` plugin is the reference ([source](../../src/builtin/triggers.gene)). It combines the registry rows above with these calls:

```gene
(host .PluginHost:contribute "feature_slots" {^name "triggers" ^summary "The workspace scheduler."})
(host .PluginHost:service "scheduler" ^slot "triggers" (fn [] (run_scheduler scheduler)))
(host .PluginHost:put_record "trigger" "t-1" {^every_ms 60000})
```

- `service name body ^slot ^quiesce` runs `body` outside callback deadlines. It starts only after the activation is published; a failed replacement leaves the previous producer running. `quiesce` runs when the service stops producing, and the task is cancelled when the activation retires. A replacement is a new activation, so a service resumes from its records. Registering or removing an unrelated plugin leaves the service running.
- A `feature_slots` row `{^name slot}` claims a single-producer feature; a service with `^slot` runs only while its plugin holds it. The holder is the one row with `^takeover true`, otherwise the single claimant, otherwise the previous holder. Two takeovers, or several claimants with no previous holder (as at startup), are a conflict and no producer runs until you disable one plugin or claim with `^takeover`. An initiator's name may use a claimed slot as its namespace ([Participants](participants.md)).
- `put_record kind key value`, `record`, `records` and `delete_record` keep workspace-scoped records that belong to the feature, so a replacement under another plugin id reads the same data. Kinds are at most 128 bytes without `|`; keys at most 256 bytes; a value cannot be nil.
- Admit work through `admission/host` with the plugin's own `initiators` row; an initiator may declare `^check_in` with a decision use id.
