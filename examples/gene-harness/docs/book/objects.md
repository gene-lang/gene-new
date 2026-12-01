# The workspace, manager and session objects

This chapter covers code that needs to look inside the Harness or change it: three objects, `workspace`, `manager` and `session`, give response code, `/run`, the REPL and plugins direct access to the running host. After it you can read internals by property path, call operations as messages, list what any object accepts, and know when a change takes effect.

There is no separate catalog or descriptor: reflection is ordinary access. Read a property, send a message, or ask Gene what a value accepts with `($runtime/messages value)`. These objects expose internals and filter nothing; the checks that exist (revision conflicts, the manager-host gate) live inside the operations that own them, and reading internals directly can reach past them.

| Object | What it is |
| --- | --- |
| `workspace` | The root of this host, with access to everything in it. |
| `manager` | The manager root, the shared defaults and the workspaces under it. |
| `session` | The current conversation, when code runs as part of one. |

## Reach the objects

Response code, `/run`, the REPL and cards have the three names bound. Plugin modules have closed scope and call accessors from `src/plugin_api.gene`:

```gene
(import current_manager current_session current_workspace ^from "src/plugin_api.gene")

(fn show_root [] (/root (current_workspace)))
```

`current_workspace` and `current_manager` work from activation onward, including in background tasks. `current_session` returns the session of the call, or nil where there is none: activation, background tasks and view actions. Spawned tasks inherit their parent's session. A view action reaches a session explicitly with `(workspace .session id)`.

> **Watch out:** A `/sh` child or a standalone `gene run` is another process and has no objects. From a script use the CLI, such as `gene-harness --session ID run CODE`; browsers use the authenticated routes. Recovery has its own plugin-free surface.

Calling an accessor outside a host fails with `This code is not running in a Harness host.` (code `unavailable`).

## Read by property path

Every internal value is reachable by path. A path is a value, not a call:

```gene
workspace/root                       # the workspace directory
workspace/h                          # the kernel Harness: registries, plugins, event bus
workspace/runtime                    # the HarnessRuntime
workspace/sessions                   # the SessionManager
workspace/services/values/commands   # any host service
workspace/workspace                  # the composition store
workspace/events                     # the event store
session/id
manager/root
```

A path whose last segment starts with a dot, such as `session/.title`, calls a message that takes no arguments:

```gene
session/.title            # "New conversation"
session/.record           # the stored record: title, kind, status, model settings, revision
session/.state            # the live SessionState: history, current round, outputs, console
session/.round            # the current or latest round record, or nil
workspace/.revision       # the composition revision being read
workspace/.registries     # every registry name, including plugin-created ones
manager/.running?         # whether this host is the manager and controls workspaces
```

A session's state and record are messages because a session can be unloaded and reloaded. The in-process log ring is a function-valued property: `(workspace/logs ^type "model/*" ^target {^session "s"} ^limit 50)` returns the matching records, newest last.

These values are cyclic, which is safe. They print with `(cycle)` and `(seen)` markers, `==` terminates, and `$freeze` raises a catchable fault.

> **Watch out:** A printed value goes wherever you send it. `(append_prompt "x" workspace)` puts internals in the conversation and sends them to the provider.

## Send messages

Operations are messages sent with a dot and the name. Named arguments follow:

```gene
(workspace .sessions ^q "audit")                    # {^sessions [...] ^needs_attention [...] ^next ""}
(let other (workspace .session id))
(other .rename "Audit")
(other .submit "Run the checks.")                   # returns the admission receipt
other/.round
(other .answer batch_id answers)
(other .cancel)
(other .delete)
(workspace/logs ^type "model/*" ^limit 5)
```

`(workspace .sessions)` filters by `^q ^kind ^status ^attention ^trigger ^since ^until ^after ^limit` and returns the records, the ones needing attention, and a `next` cursor. `.session id` fails with `session X does not exist` (code `not_found`).

Model code is not restricted in what it does to other sessions: these messages call the same operations as the operator's routes. A round started with `.submit` is not a delegated child and has none of delegation's parent ownership or budgets; use `delegate` for those ([Delegation](delegation.md)). `.transcript` returns the same records the operator sees, including REPL activity; REPL activity enters a model's history only if code reads it and sends it there.

An unknown message fails with `no message 'logs' on HarnessWorkspace`.

## Reflect on what an object accepts

```gene
($runtime/messages session)      # entries: send, kind, signature (with @doc), protocol
($map ($runtime/messages manager) (fn [entry] entry/send))
(workspace .registries)          # every registry
(workspace .rows "functions")    # real rows; a function row's fn is callable
(workspace .row "docs" "harness/objects")
(workspace .plugin "image")      # state, reason and declared contributions
(discover "topic")               # topic search over contributions
```

Each entry has `send` (the message name), `kind` (`direct`), and a `signature` with the parameter list, the declared result and the literal `@doc`. Every public message on these objects declares its result and a doc string, so the list is the contract.

A disabled or failed plugin stays inspectable through `(workspace .plugin id)`, keeping its state, reason and declared `provides`. Its functions are not bound, so calling one is `undefined symbol`.

## What each object offers

`workspace` (a `HarnessWorkspace`):

| Group | Messages |
| --- | --- |
| Sessions | `sessions`, `session`, `create_session`, `search_sessions`, `stop`, `restart` |
| Registries | `registries`, `rows`, `row`, `revision`, `commands`, `views` |
| Plugins | `plugins`, `plugin`, `enable_plugin`, `disable_plugin`, `restore_plugin`, `validate_plugin_plan`, `apply_plugin_plan`, `plugin_plan_result`, `plugin_history`, `revert_plugin`, `pin_plugin_history` |
| Settings | `settings`, `setting`, `set_setting`, `set_settings`, `reset_setting`, `settings_groups`, `setting_choices`, `model_selection`, `metadata`, `update_metadata` |
| Keyboard and tabs | `keyboard`, `bind_key`, `clear_key`, `restore_key`, `clients`, `client_view`, `navigate_client`, `invoke_client_action`, `client_request` |
| Features | `triggers`, `create_trigger`, `update_trigger`, `delete_trigger`, `trigger_occurrences`, `notifications`, `notification`, `post_notification`, `acknowledge_notifications`, `clear_notifications`, `notification_action`, `channel_status`, `channels`, media and voice reads, `appearance`, `set_appearance`, `theme_tokens` |

`session` (a `HarnessSession`): `state`, `record`, `title`, `round`, `receipt`, `command_receipt`, `transcript`, `rename`, `edit`, `delete`, `submit`, `command`, `cancel`, `cancel_command`, `answer`, `model`, `preview_model`, `select_model`, `card_action`, `card_receipt`, `cards`, `voice`, `claim_voice`, `voice_timings`, `media`, `delegations`, `recover_delegations`, `cancel_delegation`, `slack_thread`, `add_to_slack`, `acknowledge_attention`.

`manager` (a `HarnessManager`): `root`, `running?`, `workspaces`, `workspace`, `control`, `models`, `refresh_models`, `model_configuration`, `save_model_configuration`, `set_default_model`, `settings`, `setting`, `set_setting`, `set_settings`, `reset_setting`, `connect`, `login_status`, `cancel_login`, `accounts`, `account_action`.

Plugins do not add messages to these objects, because a type's messages are fixed once its module loads. Contributed operations remain registry rows with supervised callables, found through `(workspace .rows "functions")` or `discover`.

## When a write takes effect

Most writes apply at once. Plugin changes depend on the caller, and the result says which happened:

| Called from | `boundary` | Result |
| --- | --- | --- |
| A response or `/run`, or a plugin callback inside one | `turn` | `{^status "queued" ...}`; applied when the turn commits, discarded if it is cancelled. |
| Anywhere else, such as a view action | `immediate` | The applied change and its revision. |

```gene
(workspace .disable_plugin "image")   # {^id "image" ^status "queued" ^boundary "turn"}
```

Some work returns before it finishes: `.submit`, `.command`, `.refresh_models` and `.connect`. Read the object again in a later evaluation to see the outcome. Response code cannot keep a subscription after its turn: plugins subscribe through `PluginHost:subscribe`, and browsers and scripts use the authenticated event stream.

A stale revision fails with code `revision_conflict`, for example `(session .rename "x" ^revision 99)`. Omit `^revision` to use the current one.

## The manager

`manager` exists in every host with the same messages, but not every message works everywhere:

| Message | Manager host | Ordinary workspace |
| --- | --- | --- |
| `manager/root`, `.model_configuration`, `.models`, `.settings` | Local | Local; no running manager needed |
| `.set_default_model`, `.save_model_configuration`, `.set_setting`, `.set_settings`, `.reset_setting` | Local, revision-checked | Local, revision-checked |
| `.workspaces` | Live status | Read from the workspaces directory, status `unknown` |
| `.workspace`, `.control` | Available | Fails with code `unavailable` |

`.control` and `.workspace` outside the manager host fail with `Workspace control needs the manager host. Run this from a manager conversation.` In the manager host, `workspace` is the manager's own workspace; reaching another workspace's sessions needs a connection between hosts.

```gene
manager/root
(/workspaces manager/.workspaces)
(manager .control "start" {^id "alpha"})        # manager host only
(let config manager/.model_configuration)
(manager .set_default_model {^provider "anthropic" ^model "claude-opus-5-5"} config/digest)
```

## Settings

`workspace` owns writes to `config.gene`; `manager` owns the shared defaults in the manager root's `settings.gene`. Each setting reports its definition, `value`, stored value, shared value, inherited value, `default` and `source`:

```gene
(workspace .setting "turn_limit")          # {^key ^value 24 ^source "default" ^default 24 ...}
(workspace .set_setting "turn_limit" 40 ^expected digest)
(workspace .set_settings {^provider "anthropic"} ^reset ["effort"] ^expected digest)
(workspace .reset_setting "turn_limit")    # inherit the shared value or the default
workspace/.model_selection                  # what the next round would use, and why
(manager .set_setting "turn_limit" 40 ^expected digest)
```

Each save writes one store against that store's digest; an invalid value or stale digest saves nothing. Groups, scopes, choices and the Settings screen are in [Settings](settings.md).

## Tabs and keyboard

Browser-local state belongs to one tab, and asking about a tab never changes workspace defaults:

```gene
workspace/.clients                               # connected tabs and their client ids
(workspace .client_view client)                  # the tab's selected view and presentation
(workspace .navigate_client client "harness")    # switch that tab
(workspace .invoke_client_action client "view/toggle")
workspace/.keyboard                              # binding, default, source, context, conflicts, owner, digest
(workspace .bind_key "view/toggle" "Ctrl+Shift+KeyK" ^expected digest)
(workspace .clear_key "view/toggle" ^expected digest)
(workspace .restore_key "view/toggle" ^expected digest)
```

An absent or silent tab fails with code `unavailable`. Chords use event codes; overrides are stored by action id in the workspace-only `keyboard_bindings` setting, so they survive a plugin being disabled.
