# Architecture and lifetimes

This chapter says who owns each piece of the Harness and how long it lives: the process and its workspace, the services a host opens, sessions, rounds and turns, the published plugin composition, and the files under `.gene-harness/`. After it you can find the module that owns a behavior, predict what survives a restart or a plugin replacement, and know where a repair step runs.

It is a map for plugin authors and contributors. Behavior that has its own chapter is linked, not repeated: [Turns and rounds](turns.md), [Plugins](plugins.md), [Registries](registries.md), [Records and wire contracts](protocol.md).

## Layers and owners

Three layers own everything, and each layer works without the ones above it:

| Layer | Owns | It must work without |
| --- | --- | --- |
| Recovery kernel | Workspace lock, event store, session index, composition, registries, supervision | plugin activation, the loop, feature hosts |
| Loop | Round admission, the turn pipeline, protocol records, response grammar, patch order, the core `Outcome`, questions, operator control | any contribution |
| Contributions | Commands, functions, prompts, docs, providers, components, triggers, turn participants | nothing: a built-in plugin can be disabled, replaced and restored like a stored one |

```text
operator / browser / CLI / Slack
        |
  web + channels            (transport, snapshots, delivery sequences)
        |
  runtime services          (round controller, sessions, commands, hosts)
        |
  agents                    (turn loop, evaluation, history, provider call)
        |
  kernel                    (registries, seams, hooks, composition, events)
        |
  storage                   (event store, blobs, composition, modules)
```

Each mutable subsystem has one owner. Dependencies are passed in at construction, and a consumer reads the owner's state instead of copying fields.

> **Why:** a corrupt plugin or application file must not strand repair. The kernel is small enough to open on its own, and the doctor command works from it.

There is no authority code. Response code and plugins receive the standard library; process isolation belongs to an OS sandbox. Plugin receivers enforce contracts and lifetimes, not a security boundary.

## Startup modes

A runtime opens in one of three modes, chosen at start:

| Mode | Started by | Opens |
| --- | --- | --- |
| `normal` | `gene-harness web`, the manager, a launcher | kernel, loop and feature services; activates the composition |
| `doctor` | `gene-harness doctor` | kernel services only; no execution configuration, no plugin activation |
| `recovery` | `--recovery` page, `enable`, `disable`, `restore`, `revert` | composition metadata and the event store without activation; corrupt application data cannot block repair |

The workspace is chosen by `--workspace DIR`, then a non-empty `GENE_HARNESS_WORKSPACE`, then the launch directory. A relative path resolves against the launch directory before ownership is taken. See [Getting started](getting_started.md) for launch options.

## Host services

`HostServices` is the static composition root. It is a table of named services in [runtime_services.gene](../../src/runtime/runtime_services.gene). Each entry has a layer (`kernel`, `loop` or `feature_host`), the services it requires, and open, recover, quiesce and close functions. The table decides construction order, quiescence, and reverse-order destruction. Requirements may differ per mode.

| Layer | Services (in rough dependency order) |
| --- | --- |
| kernel | `ownership`, `layout`, `configuration`, `settings`, `appearance`, `events`, `workspace`, `plugin_services`, `kernel`, `runtime`, `catalog`, `sessions`, `repair` |
| feature hosts | `inbox`, `notification_host`, `readiness`, `voice`, `plugin_api`, `channel_queues`, `cards`, `media`, `delegations`, `images`, `commands`, `actions`, `operator`, `computer`, `manager`, `models_host`, `decisions`, `host_objects` |
| loop | `core_prompt`, `controller`, `participants`, `plugins`, `initial_session` |

Borrowed dependencies are references to an existing owner: closing a nested graph never closes them. The `runtime` value index is the first place to look for a service. A plugin never sees the table; it reaches a service through a seam or a host facade ([Plugins](plugins.md)).

The runtime constructs one round controller. Command admission, delegation and trigger hosts receive the controller at construction. Loop construction and resumption live in [loop_services.gene](../../src/runtime/loop_services.gene); browser observer lifetimes live in [observers.gene](../../src/web/observers.gene).

## Workspace and process lifetime

A workspace is a project directory with exactly one owning host process. The host holds the lock at `.gene-harness/lock` for its whole life and must hold it before mutating workspace state. Its sessions load on demand and may run concurrently.

```text
start:  lock -> layout -> events (validate catalog) -> workspace -> kernel
        -> sessions -> repair -> activate composition -> ready
ready:  connection metadata is published (workspace, protocol, epoch, endpoint)
stop:   close admission -> cancel rounds -> write receipts -> close services -> release lock
```

- **Ready.** Connection metadata is written only when the host is ready. It names the canonical workspace, protocol, epoch and endpoint.
- **Stop.** `/stop`, `/restart` and `gene-harness stop` close admission for rounds, commands and triggers before draining work. The host writes `shutdown.gene` with the cancelled round ids, then cancels each running round and writes its cancelled receipt. Services stay alive while dependent tasks and plugin retirements finish. All cleanup slots are tried, and a cleanup that cannot be confirmed remains an error. A five-second watchdog exits the process if shutdown does not finish.
- **Restart.** A restart exits with status 75. The supervising launcher restarts the host and keeps the listening port. Any other status ends supervision. A direct `gene run` start has no supervisor, so a restart request stops the process and logs `host/restart_unsupported`.
- **Credentials.** Owner credentials survive ordinary restarts. If the port changes, the origin changes, and the connection link from `link` restores access; browser drafts stay scoped to their workspace and origin.

Another process that finds the lock held fails with `WorkspaceInUse`.

## Storage layout

All state lives under `<workspace>/.gene-harness/`:

```text
.gene-harness/
  lock  owner                 workspace ownership and process identity
  config.gene                 workspace execution settings
  workspace.gene              workspace metadata and UI defaults
  composition/  ACTIVE        desired composition records, accepted revision
  modules/  modules/source    content-addressed plugin source archive
  events/                     durable streams: workspace audit log, one per session
  sessions/                   session listing projection
  blobs/                      content-addressed history, recall and receipt bodies
  media/  channels/           operator attachments; Slack queues
  notifications/              producer inbox and opened watermark
  ui-actions/                 workspace action receipts
  web_secret  web_sessions    owner token; generation-bound browser credentials
  connection  link  cli_cookie  web_port   live endpoint and client state
```

| State | Notes |
| --- | --- |
| `events/` | Unbounded: there is no log window and no trimming. The workspace stream is an audit log of composition and lifecycle events; session streams are the operator transcript. A checkpoint compacts the representation and never discards an event. |
| `blobs/` | Writers hold a lease through admission and receipt publication. Collection stops new writers, runs when the host is idle, and keeps every body reachable from the remaining projections and the event store's fallback generations. |
| `composition/ACTIVE` | The accepted revision; see [Composition and generations](#composition-and-generations). |
| `web_secret`, `web_sessions` | Owner-only files. `auth reset` replaces the secret and invalidates every credential. |

Appearance is a browser cookie shared by hosts on the same hostname. It is not workspace state, and recovery reads the same cookie with built-in themes.

## Sessions, rounds and turns

| Unit | Owner | Lifetime |
| --- | --- | --- |
| Session | session manager | Durable conversation: transcript stream, history, metadata. Loaded on demand and unloaded after `idle_timeout_ms` of inactivity (600,000 ms by default) when the command owner's policy permits; a command that is admitted but has not started its task blocks unloading. |
| Round | round controller | One admitted request through completion, suspension or interruption. The receipt is the authority for admission, cancellation and restart recovery. |
| Turn | turn loop | One model exchange, evaluation and one `turn/end`. It leases the current composition and runs evaluation in a Gene task scope. |

The session listing is a projection. A stale listing never turns a completed receipt into interrupted work or hides a running one.

Round admission records the request id, submission sequence and digest before work can start. The controller keeps one frame per session with its task, watcher and completion state. A turn's lease is released when the turn ends; cancellation joins the work the response spawned first. A detached reference holds no lease, and helpers handed to a turn reject use after it closes. Late printing is still operator output. The rules are in [Turns and rounds](turns.md).

The loop owns the core `Outcome` grammar. Voice and delegation own their extension schemas and participants; feature data never adds fields to the core type ([Participants](participants.md)).

## Composition and generations

A **composition** is the set of plugin entries a workspace wants, and a published **generation** (snapshot) is what readers see.

- **Defaults and overrides.** A profile supplies built-in entries. The store keeps at most one entry per id: no override selects the default, a disabled default removes it, an enabled stored entry replaces it, and a disabled stored entry leaves it inactive. Replacing a taken id is explicit.
- **Revisions.** The desired revision, the accepted revision (`ACTIVE`) and the readiness observation are separate. `ACTIVE` advances after reconciliation accepts the desired set. Pending plugins may wait for dependencies. Offline repair changes desired state without claiming readiness.
- **Carry.** An entry is carried when its plugin, entry policy, row data and resolved requirements are unchanged. A carried entry keeps its activation, rows, services and receiver. Only changed, pending and departed entries, plus consumers whose selections they change, are staged, so replacing a provider restarts that provider and its consumers, not every plugin. Reviewed live Apply is the exception: it restarts the whole set.
- **Publication.** A generation commits when the snapshot cell becomes current. Observers, metadata, the change notification and the retirement drain run after the commit. A failure there is recorded as a publication diagnostic and never rolls the tables back or changes a plugin's status.
- **Leases.** A reader (a turn, a view render, a route) claims one snapshot with a lease. A replaced instance retires after its final reader releases; one failing retirement ticket does not strand the ones behind it.
- **Registering from a response.** `register_plugin` stores content-addressed source and queues publication at the turn boundary. A queued result is not an installation receipt ([Plugins](plugins.md)).

> **Why:** a long turn keeps seeing the plugin set it started with, and a replacement never changes code under a running response.

The registry ledger owns contributions and cleanup slots, Cordis owns instance activation and retirement, immutable snapshots own selection and reader leases, and the composer's bridge tracks reconciliation and the last published set.

## Registries, seams and hooks

A plugin extends the Harness only by contributing rows to named registries through its `PluginHost`. The built-in registry catalog is [builtins.gene](../../src/registries/builtins.gene); the kernel interprets it with the same machinery a plugin uses to define its own registry ([Registries](registries.md)).

| Mechanism | Use |
| --- | --- |
| Registry | A typed set of rows with a schema and callback names (`functions`, `commands`, `prompt`, `docs`, `providers`, `hooks`, `http_routes`, `web_components`, `event_types`, ...) |
| Seam | A named service one plugin provides and others resolve (`sessions/host`, `models/host`, `decisions/host`) |
| Hook point | A declared place where `hooks` rows run, `collect` or `coordinator` style (`request/prepare`, `history/compact`) |
| Feature slot | A single-producer name independent of plugin id; another plugin takes it only with `^takeover` |
| Service | A plugin's long-lived work: starts after publication, quiesces before a successor starts, is cancelled on retirement |
| Feature record | `put_record`/`records` state that is authoritative for a feature and outlives one implementation |

Every contribution is owned by the activation that made it. Retiring the activation removes its rows, seams, hooks and subscriptions together. Plugin state updates append immediately: there is no turn-wide transaction that rolls back external effects, so features doing external work record intent and result receipts and reconcile uncertainty on recovery.

## Source map

| Directory | Contents |
| --- | --- |
| `src/kernel/`, `src/kernel.gene` | Harness object, registries, seams, hooks, composition bridge, events, log. The facade `kernel.gene` is the host-facing entry point. |
| `src/registries/` | Registry catalog, row contracts, resource ownership |
| `src/agents/` | The loop: turn loop, evaluation, response splitting, outcome, history, next request, provider selection and call, instructions |
| `src/runtime/` | Services: bootstrap, `runtime_services`, round controller, sessions, commands, composition, plugin receivers and SDK list, delegations, cards, check-ins, settings, maintenance |
| `src/storage/` | Event store, event catalog, composition store, module registry, workspace repair, media and image stores |
| `src/web/` | HTTP server, routes, auth, push hub, snapshots, appearance, recovery page |
| `src/ui/`, `src/notifications/`, `src/channels/`, `src/audio/` | Views and actions, inbox, Slack and other channels, speech |
| `src/cli/` | The `gene-harness` command line |
| `src/builtin/`, `src/profiles/` | First-party plugins and the profiles that list them |
| `src/plugin_api.gene`, `src/public/` | The plugin SDK: declarations and public helper modules; a plugin imports nothing else |

`src/plugin_api.gene` holds declarations only. Persistence is split across `composition_store`, `module_registry`, `workspace_activation` and `workspace_repair`, with an acyclic dependency direction.

## Recovery and doctor

On normal and doctor startup the order is fixed: validate the event catalog (including cold streams) before any repair write, repair sessions from their receipts, then sweep all sessions.

1. **Catalog validation.** Required core records are checked against [event_catalog.gene](../../src/storage/event_catalog.gene).
2. **Receipt repair.** Session recovery reads round receipts and preserves cancellations and recorded question actions. A turn ends only once: finalization is idempotent across the loop, the controller and cold recovery.
3. **Sweep.** Every stream is scanned and each interrupted call gets an `interrupted` result with outcome unknown. Operator image runs outside running rounds are closed by this sweep.

Plugin repair is offline and needs no model:

```text
gene-harness doctor
gene-harness disable <id>
gene-harness enable <id>
gene-harness restore <id>
gene-harness revert <id> --revision N
```

A plugin whose activation fails, or whose stored source fails to load at boot, is **quarantined**: it is marked quarantined and the rest of the workspace starts. `doctor` lists findings, and `enable`, `disable` and `restore` repair them ([Plugins](plugins.md)). The `--recovery` page serves the default UI without plugin renders or theme overrides, so the operator can still read sessions and change settings.

Recovery never repeats arbitrary plugin effects. It reconciles what the receipts say happened, and a work item whose outcome is unknown is reported, not rerun.
