# Turn participants and Outcome extensions

This chapter covers plugins that take part in every turn: a turn participant runs mandatory callbacks around the model call, an Outcome extension adds a checked optional field to `(Outcome ...)`, and an initiator row decides what kind of source may start a round. After it you can store data the model supplies, add context to the next request, defer a completion, and know what happens when your callback fails.

These are separate from optional [hooks](registries.md): they are mandatory, run in a fixed order, and cannot suppress the Harness's core records. The turn they run in is described in [Turns](turns.md); how a plugin publishes rows is in [Plugins](plugins.md).

## Store checked model data

A plugin that remembers facts the model supplies needs an Outcome extension (the field and its validation) and a participant (the commit that stores it):

```gene
(Plugin ^id "notes"
  ^requires [{^registry "turn_participants"} {^registry "outcome_extensions"}]
  ^activate (fn [host]
    (host .PluginHost:contribute "outcome_extensions"
      {^name "notes/facts"
       ^schema (fn [context value]
         (if (!= ($head value) List)
           (return {^error "facts must be a list"}))
         {^value value})})
    (host .PluginHost:contribute "turn_participants"
      {^name "notes/memory"
       ^commit (fn [context state value]
         (let facts (value/outcome/extensions .get "notes/facts"))
         (if (&& (== value/kind "done") ($present? facts))
           (host .PluginHost:update_state {^facts facts}))
         nil)})))
```

After it is active, the model may finish with:

```gene
(Outcome ^^done ^reply "Saved." ^extensions {^notes/facts ["A preference."]})
```

A rejected value is a repair request, not a failure. A non-list answers `Outcome extension notes/facts: facts must be a list` in the next request. Omitting the field requires no write. Explain the field in a prompt or docs row so the model knows when to supply it.

> **Why:** A schema only validates; durable work happens in a participant's `commit`, after the whole turn is evaluated and validated. A rejected or abandoned turn writes nothing.

## The turn transaction

The coordinator takes one composition lease for the turn and selects the participant rows from it once. Later phases never look up a newer generation, so a plugin replaced during the turn still finishes it. Participants run in `^priority` order (lower first, default 0), then by name; cleanup runs in reverse order of acquisition.

| # | Phase | Runs | Purpose |
| --- | --- | --- | --- |
| 1 | `begin` | once per participant | Acquire per-turn state. |
| 2 | `request_items` | before the request is built | Add input to the next request. |
| 3 | `request_admitted` | just before the model call | Record durable correlation. |
| 4 | `bindings` | before the response is evaluated | Publish names to response code. |
| 5 | `response_recorded` | after the response is saved | Acknowledge inputs. |
| 6 | `validate_outcome` | after evaluation | Reject fields or defer completion. |
| 7 | `commit` | after validation | Admit staged work. |
| 8 | `finalize` | always, including after failure | Durable boundary work. |
| 9 | `release` | always, in reverse order | Free what `begin` acquired. |

A participant declares only the callbacks it needs. `limit` is a tenth callback, used when a round is already at its turn limit and no model turn runs; only participants that declare it are selected for that boundary.

The model is not a transaction participant: files already patched, model calls already recorded and child work already committed cannot be rolled back. Every phase marks its entry before invoking the callback, so a callback whose result is lost is never invoked again.

## Participant callbacks

Every callback takes `[context state value]`.

| Argument | Contents |
| --- | --- |
| `context` | Immutable data: `workspace_root`, `session_id`, `round_id`, `turn`, `round_turn`, `turn_limit`, `composition_revision`, `collection` (Bool), `boundary` (`"turn"` or `"limit"`). No runtime, manager or snapshot. |
| `state` | A mutable map private to this participant for this turn. It exists from `begin`, even if acquisition failed part way. |
| `value` | Phase data, below. |

`value` by phase:

| Phase | `value` |
| --- | --- |
| `begin`, `request_items`, `request_admitted`, `bindings` | nil |
| `response_recorded` | `{^patch_files ^reply_hint}` |
| `validate_outcome`, `commit`, `finalize` | A turn result: `{^kind ^error ^outcome ^questions ^request_items ^media}` |
| `release` | `{^result ^turn_end_durable ^errors}` |

`kind` is `done`, `continue`, `questions` or `error`. `outcome` is `{^done ^reply ^attention ^has_questions ^has_prompt ^extensions}`; each question is `{^id ^prompt ^kind ^choices ^recommended ^multi}`; each request item is `{^id ^header ^value ^source ^settled}`. Test `value/kind == "done"` before a final-only write: an earlier participant may already have deferred the completion. In `release`, `^errors` are summaries (`participant`, `phase`, `code`, `message`), never exception objects, and `^turn_end_durable` says whether the turn's terminal record is durable; release must not dispatch fenced work when it is false.

Data in `value` and `context` is frozen: `(value .put ...)` raises a fault.

## Return values

| Phase | Return |
| --- | --- |
| `begin`, `request_admitted`, `response_recorded`, `finalize`, `release` | Ignored. A raised error is still a failure. |
| `request_items` | nil or a list of at most 64 items; see [Request items](#request-items). |
| `bindings` | nil or a map; see [Bindings](#bindings). |
| `validate_outcome` | nil or `{^error TEXT ^request_items [...] ^defer_done BOOL}`, every field optional. |
| `commit` | nil or request items. |
| `limit` | nil, or a map with `state` that selects the owned suspension; at most one participant may return one. |

A wrong shape is a failure with code `invalid_result`, for example `Return at most 64 request items.` or `Unknown validation verdict field X.`

## Request items

`request_items` adds input to the next request. Each item has a local `id` (lowercase letters, digits, `_`, `-`, up to 64 characters, distinct within the call) and a string `value`; `source` (a nonempty string up to 256 bytes) and `settled` (Bool, default true) are optional:

```gene
{^name "notes/memory"
 ^request_items (fn [context state value]
   (if (== context/round_turn 1)
     [{^id "reminder" ^value "Ask before deleting notes."}]
     else nil))}
```

The Harness assigns the id `<turn>.notes/memory/reminder`, the header `[<turn>.notes/memory/reminder]` and the source `participant:notes/memory/<source>`, so one participant cannot write under another's ids. `commit` and `validate_outcome` use the same item shape; items returned there continue the turn instead of finishing it.

## Bindings

`bindings` publishes names for response code. For participant `notes/memory`, a returned `{^generation "one" ^twice (fn [n] (* n 2))}` is reachable as `notes/memory/generation` and `(notes/memory/twice 21)`:

```gene
{^name "notes/memory"
 ^bindings (fn [context state value] {^generation "one" ^twice (fn [n] (* n 2))})}
```

Data is frozen; functions stay callable. A participant cannot overwrite `Outcome`, `workspace`, `manager`, `session`, `doc`, `discover`, `append_prompt_at`, `attachment`, `recall`, another participant's namespace or a function row of the same name. The owner id must read as one symbol. A conflict found while merging fails the round and quarantines the participant (see [Failures](#failures)).

> **Why:** Public bindings are namespaced by `OWNER/NAME` so independent plugins compose without coordination. Capabilities that need supervision belong in the `functions` registry.

## Validate and defer

`validate_outcome` runs next to the core checks. It may reject its own fields or add context, and it may defer a `done` while owned work remains; it cannot make an invalid Outcome valid:

```gene
{^name "gate/review" ^priority -10
 ^validate_outcome (fn [context state value]
   (if (&& (== value/kind "done") (== context/round_turn 1))
     {^request_items [{^id "review" ^value "Confirm the final work before finishing."}]
      ^defer_done true}))}
```

`^error` text becomes a repair request prefixed with the participant name. `^defer_done true` needs request items, or it fails with `Deferring completion requires owned request context.` and turns a `done` into a continuation.

`commit` runs participants in order and each sees the completion status left by the previous ones. Each participant's `commit` is entered once; a later failure does not rerun an earlier commit.

## Outcome extension schemas

An `outcome_extensions` row has `name`, a callable `schema`, and optional `summary`, `tags` and `docs`. The name is `OWNER/FIELD`, with the contributing plugin's id as owner. A schema takes `[context value]`, is pure, and returns exactly one of:

| Return | Effect |
| --- | --- |
| `{^value DATA}` | Accepts and normalizes the data. May add `^warning TEXT`. |
| `{^error "reason"}` | Rejects with nonempty text; the model gets a repair request. |

`context` carries the turn fields above plus `extension` (the key) and `outcome` (`done reply attention has_questions has_prompt`). `value` is frozen inert data: scalars, lists and string- or symbol-keyed maps up to 32 levels; functions and other live values are rejected as `Turn extensions accept inert scalars, lists and maps, not live values.`

Errors in the model's data and errors in your code differ. A rejection is a repair. A raised error, a panic or an exhausted budget aborts the round with a `ParticipantFailure` naming `outcome/schema` and the key, and the schema is not replayed. The schema uses the contributor's budget, not the wider response budget.

A request that names an unknown key fails with `Unknown Outcome extension X; use an active owner's declared field.`, and a non-map `^extensions` with `Outcome extensions must be a map of registered keys.`

## Host-owned short spellings

The host owns four extension rows and declares short spellings that the leased `Outcome` constructor translates before validation:

| Key | Short spelling |
| --- | --- |
| `voice/audio_reply` | `audio_reply` |
| `delegation/wait` | `wait` |
| `delegation/result` | `result` |
| `delegation/wake_on_questions` | `wake_on_questions` |

```gene
(Outcome ^wait "all")                              # same as ^extensions {^delegation/wait "all"}
```

An `alias` belongs to the row that declares it and only a profile built-in may declare one; a plugin that does fails with `Outcome extension keys belong to their contributor's namespace; short spellings belong to the host.` Supplying both forms in one Outcome fails with `Outcome supplies both KEY and its short spelling ALIAS.` The core `Outcome` type has no feature-specific fields.

A schema may also return `^suspend true` to admit a suspension without a continuation prompt (delegation's `wait` does). Only one key may do so, a suspended Outcome cannot finish or ask questions, and a participant that handles the suspension must exist; no public participant can, so plugins do not return it. Feature-specific limits live in the schema, as delegation's refusal of `wait` with `done`.

## Naming and ownership

An extension key and a participant name are `OWNER/NAME` where `OWNER` is the contributing plugin's id; participant names have exactly one segment below the owner and at most 192 bytes. Claiming another owner's namespace, duplicating a key, or shadowing a core field fails registration:

```text
Public participants use their owner's namespace.
Use one participant name below the owner namespace.
Outcome extension keys belong to their contributor's namespace; short spellings belong to the host.
```

Unknown fields fail too (`Unknown turn participant field X.`, `Unknown Outcome extension field X.`). A participant row accepts `name`, `priority` (Int), `summary`, `tags`, `docs`, `request_record` and the callbacks above. Both registries are reached with `^requires [{^registry "turn_participants"} {^registry "outcome_extensions"}]`. Names reserved for the host are `core/delegation`, `core/cards`, `core/voice` and `core/plugin_recovery`.

## Failures

A mandatory callback error, timeout or panic aborts the round. It never becomes an optional-hook warning or another model iteration, and it names the participant and phase:

```text
Turn participant notes/memory failed in commit: Callback cancelled or its budget expired.
```

Codes include `callback_error`, `timeout`, `cancelled`, `panic`, `invalid_result` and `invalid_definition`. All acquired participants still get `finalize` and `release`; a failed finalizer does not skip the others or the turn's terminal record, and a release failure after a durable terminal record fails the round with a separate diagnostic.

An unexpected failure in a stored plugin's participant also quarantines that plugin's participant callbacks for later turns. Its functions, providers and other rows stay available, so the model can still repair it. The first request of the next round carries a notice:

```text
[2.plugins]
notes: turn participants quarantined after commit: <message>
Their other capabilities remain available. Repair with register_plugin ^^replace, or explicitly re-enable/restore the plugin to retry its participants.
```

A successful republish, enable, restore or revert clears it. The quarantine is tied to the source digest and survives restart. A late failure from a replaced generation cannot quarantine its replacement, and operator cancellation does not quarantine a healthy participant. Host participants are never excluded. An invalid Outcome discards new delegation staging; effects already admitted keep their receipts.

## Initiators

An `initiators` row decides which sources may start a round and whether the source is an operator. The round controller keeps admission, ordering and cancellation; the row owns the spelling and policy.

```gene
(host .PluginHost:contribute "initiators"
  {^name "triggers/schedule" ^kind "plugin" ^prefix "triggers:" ^!operator
   ^check_in "trigger/check_in"
   ^normalize (fn [context input]
     {^kind "plugin" ^owner "triggers" ^trigger context/subject})})
```

| Field | Meaning |
| --- | --- |
| `name` | `NAMESPACE/NAME`; the namespace is the plugin id or a feature slot it claims. |
| `prefix` | Spelling of the source string, such as `triggers:`; it starts `NAMESPACE:` or `channel:NAMESPACE/`. `^^exact` makes it match whole. |
| `kind` | `plugin` or `channel`. A channel row also declares its `transport`, which equals the owner id. |
| `operator` | Required Bool: does this source speak with the operator's authority? |
| `normalize` | `[context input]`; returns input metadata or nil. `context` has `workspace_root session_id initiator text subject continued`, where `subject` is the part after the prefix. |
| `check_in` | Optional decision use id for progress check-ins. |

A `plugin` row's metadata must have `kind "plugin"` and an `owner` among the contributor's namespaces; a `channel` row's must have `kind "channel"` and its own transport. Overlapping routes are rejected (`Initiator route P overlaps NAME.`) rather than ordered by activation, and one transport has one channel initiator.

The host rows are `core/user` (exact `user`, operator), `core/trigger` (`trigger:`), `core/parent` (`parent:`) and `core/continue` (`continue:`, operator, only for continuations). An unrecognized source is a non-operator input. The admitted receipt stores `initiator_kind` and `operator`, and an existing round keeps its policy through disabling or replacing the plugin; a claimed continuation keeps its admitted metadata. Receipts without an operator flag count as non-operator. [Channels](channels.md) and [Triggers](triggers.md) use these rows.

## Round lifecycle rows

Some feature work happens outside any turn: a paused parent superseded, a failed or cancelled parent, an answered question batch, Stop. The round controller dispatches these as events to `round_lifecycle` rows `{^name ^events [...] ^handle}` in registry order:

| Event | Payload | Handler result |
| --- | --- | --- |
| `round/saved` | `{^session ^receipt}` | Ignored. |
| `round/closed` | `{^session ^round ^reason}` | Ignored. |
| `round/answered` | `{^session ^receipt ^batch}` | `true` takes over the resumption. |
| `host/stopping` | `{}` | Ignored. |

`handle` receives the payload with `^event` set to the event name. Unknown event names fail with `Unknown round lifecycle event X`. Delegation's handler is a native row; a plugin may add its own.
