# The workspace manager

This chapter covers the manager: a Harness workspace that creates, starts, stops, opens, archives and restores your other Harness workspaces from one place. After it you can launch the manager, manage workspaces from its view or by asking the model, understand configured versus effective ports, recover a stuck workspace, and call the `WorkspaceHost` seam from a plugin.

The manager is an ordinary workspace running the `manager` profile: the baseline plugins plus `workspace_manager`. Its directory is the **manager root** and every managed workspace is a child directory of `ROOT/workspaces`. The directory layout is the registry; there is no separate list. Each managed workspace keeps its own port, sessions and plugins and runs in its own detached launcher, so stopping or restarting the manager never stops them.

## Start the manager

```text
gene-harness manager
gene-harness manager --port 8081
gene-harness manager --root ~/work/harness
```

`manager` starts the Harness host for the manager root and creates the root on first run. The root is `--root DIR`, then a non-empty `GENE_HARNESS_ROOT`, then `$HOME/.gene-harness-root`; a relative path uses the launch directory. It runs under the same per-workspace launcher as `web`, so host-requested restarts and the recovery fallback work as for any workspace, and it prints `Browser: <link>` on a terminal. `gene-harness --workspace ROOT link` prints the link again.

- `manager` rejects `--workspace` (`manager hosts its root directory; use --root DIR instead of --workspace.`), and other commands reject `--root` (`--root applies only to web and manager hosts.`). `GENE_HARNESS_WORKSPACE` does not affect it.
- A directory with `.gene-harness/config.gene`, or with a `workspace.gene` that lacks the manager role, is an ordinary workspace. The manager refuses it with `DIR is an ordinary Harness workspace; choose another manager root.` rather than converting it.
- The root's `.gene-harness/workspace.gene` holds `^role "manager"`, so any launch of that directory, including `gene-harness web --workspace ROOT`, uses the manager profile.
- The manager's configured port is 8580 on `127.0.0.1`. `--port` overrides it for one launch, and `GENE_HARNESS_PORT` is ignored. A fixed port must bind: if it is occupied the launch fails instead of moving to a random port.

## Layout on disk

```text
$HOME/.gene-harness-root/       the manager root
  .gene-harness/                the manager's own state; workspace.gene has ^role "manager" ^port 8580
                                shared settings.gene and models.gene live here too
  workspaces/
    todo-app/                   a managed workspace; the directory name is its ID
      .gene-harness/
        workspace.gene          configured port: {^version 1 ^port 8091}
        web_port                the last port the host bound
        connection              the live host descriptor
        link                    the authenticated browser URL
        bootstrap.log.gene      early launcher output; truncated each launch
        host.log.gene, host.log.1.gene  launcher and host diagnostics (1 MiB segments)
  archive/
    old-demo/                   an archived workspace, restorable by name
```

Every real directory directly under `ROOT/workspaces` is listed, including one you copied or cloned there by hand. Files, hidden directories and symbolic links are not. To manage an existing project, move it into `ROOT/workspaces`. Listing never initializes a directory or loads its plugins. Operations address a workspace by its exact directory name, so a hand-placed `project ` (with a trailing space) is distinct from `project`.

A new name (Create, Rename) is 1-64 letters, digits, dots, hyphens or underscores, starting with a letter or digit; anything else fails with `invalid_name`. The manager's own state in `ROOT/.gene-harness` is never addressable as a workspace.

## Workspace operations

| Operation | Behavior |
| --- | --- |
| Create | creates `ROOT/workspaces/NAME` with its configured port; refuses an existing name (`already_exists`). Creates no conversation. `workspace_create` starts nothing; the view's Create also starts the new workspace. |
| List / inspect | name, configured port, actual port, status, startup error, plus the names in `ROOT/archive`. Inspect adds bounded diagnostics. |
| Edit port | saves the configured port. A running host keeps its listener until restarted and shows `restart to apply`. |
| Start | launches the host in a detached launcher, or reuses an already running one. Waits up to 30 s for it to be ready. |
| Open | opens the workspace's authenticated link in a new tab (view only). |
| Stop | graceful stop through the host's own control API; waits up to 10 s. |
| Restart | stop, wait for shutdown, then start with saved settings. Never starts a replacement if the stop did not finish. |
| Rename | renames the directory. The workspace must be stopped and the new name free. |
| Archive | moves a stopped workspace to `ROOT/archive/NAME`, keeping every file. A repeated name gets a suffix (`NAME-2`), shortened to stay within 64 bytes. |
| Restore | moves an archived workspace back; refused when the name exists (`A workspace named NAME already exists; rename it first.`). |
| Delete permanently | view only; see below. |

Rename, Archive, Restore and Delete hold the workspace lock and launcher lock for the whole move, so a host cannot start in a directory while it moves. A held lock refuses with `Stop the workspace before renaming it.` (or archiving, restoring, deleting). Manager operations run one at a time.

**Delete permanently** needs the Workspaces view (`view_only`: `Permanent deletion requires confirmation in the Workspaces view.`), the view's confirmation (its button passes the exact directory as `confirm_dir`). A running workspace is stopped first, and if that needs confirmation the delete waits for it. It removes the entire directory, project files included, with no undo. Only a real directory directly under `ROOT/workspaces` qualifies, and never one that contains the home directory, the manager root or the Harness installation (`protected_directory`). If removal fails partway, the workspace stays listed and the error is reported.

> **Why:** Archive is reversible and available to the model; Delete is a separate, view-only action because it is not.

## Ports: configured and effective

The **configured port** is saved in the workspace's `.gene-harness/workspace.gene`: `0` for automatic, otherwise 1024-65535 (anything else fails with `Workspace port must be 0 or 1024–65535.`). The **effective port** is what the running host bound, read from its live `connection` descriptor. The view shows both when they differ.

A host picks its listener in this order:

1. the restart handoff port of a supervised restart
2. an explicit `--port` (`--port 0` asks for a fresh free port, bypassing the rest)
3. a non-empty `GENE_HARNESS_PORT`, for hosts that are not a manager
4. a nonzero configured port
5. the remembered `web_port`, then any free port

A port from steps 1 to 4 that is not `0` must bind, or startup fails. Only the remembered port (step 5) falls back to a free port when occupied, logging `host/port_changed`. Starting with a temporary `--port` updates `web_port` but never rewrites the configured port. Manager-launched workspaces have `GENE_HARNESS_PORT` removed, so their saved port wins.

The manager flags a configured port that equals the manager's own port or another workspace's configured or actual port as a conflict. The bind remains authoritative: saving a number does not reserve it.

## The Workspaces view

The manager's default view is `workspaces`: a table with **Name**, **Port**, **Status** and **Actions**, a **Create workspace** button, and a collapsed **Archived** list with Restore. Create, Edit and Rename open as dialogs. Create starts the new workspace as soon as it exists; if startup fails, the workspace stays created and its row shows the failure, so Start retries it. Each row offers Open (when running or in recovery) or Start, Stop, Restart and Edit (port); its **More** menu has Diagnostics, Rename, Archive and Delete permanently. Classic Harness, the conversation, stays available through the View picker, docked beside the view, so you can ask the model to do the same operations.

A workspace's status is one of `checking`, `stopped`, `starting`, `running`, `recovery`, `unavailable`, `error` or `missing`. The list refreshes every 1.5 s and reads only the directory, the lock files and the host's status endpoint, so one broken workspace never blocks the rest and the list survives replacing the `workspace_manager` plugin.

Stopping or restarting a workspace with active work needs your confirmation. From the view a confirmation panel names the workspace and directory ("Active work will be interrupted") and its button repeats the operation with `confirm_busy`. Functions never confirm: they return `{^status "confirmation_required" ...}`.

## Functions for the model

`workspace_manager` contributes these functions, which use the same implementation as the view:

```gene
(workspace_list)                              # directory listing: status, ports, archived names
(workspace_inspect "todo-app")                # one workspace plus bounded diagnostics
(workspace_create "todo-app" ^port 8091)      # does not start it
(workspace_start "todo-app")
(workspace_stop "todo-app")                   # or {^status "confirmation_required" ...}
(workspace_restart "todo-app")
(workspace_set_port "todo-app" 8092)          # a running host needs a restart
(workspace_rename "old" "new")                # stopped workspaces only
(workspace_archive "todo-app")                # stopped workspaces only
(workspace_restore "old-demo")
```

No function deletes a workspace, opens a link, or returns a link, token or cookie. Open and Delete are browser-only, and results never contain credentials.

> **Watch out:** this separation confirms the user's intent; it is not a security boundary. Model code can still reach `$fs` in any workspace.

## How workspaces are launched

Start spawns a detached launcher (`gene run … web --workspace DIR --managed`) in a new session, with stdout and stderr redirected to `bootstrap.log.gene`, so it survives the manager's exit. The launcher supervises the host exactly like a hand-started `web`: requested restarts work, and a failing normal startup falls back to the recovery interface. On its next start the manager rediscovers running hosts through their `connection` files; it never starts stopped ones.

The child inherits the manager's environment with these changes:

| Variable | Child value |
| --- | --- |
| `GENE_HARNESS_ROOT` | the manager root |
| `GENE_HARNESS_WORKSPACE`, `GENE_HARNESS_PORT`, `GENE_HARNESS_OFFLINE` | removed |
| `GENE_HARNESS_SUPERVISED`, `GENE_HARNESS_STDOUT_TTY` | removed; the launcher sets its own |

Provider and model variables, API keys, `PATH`, `HOME`, `GENE_BINARY`, `GENE_HARNESS_CLAUDE_COMMAND` and `GENE_HARNESS_AUTH_HOME` pass through and are never copied into workspace files. They come from the shell that ran `gene-harness manager`, so restart the manager from a shell with new values and restart the workspace through it ([Providers](providers.md) has the selection order). Saved workspace settings are read again on every fresh launch.

Diagnostics: once started, the launcher writes records as one line of Gene data each (`(serde_v1 {...})`) to `host.log.gene`, rotating before a record would cross 1 MiB and keeping one previous segment (`host.log.1.gene`). Inspect and startup errors show redacted tails of `startup_failure`, `bootstrap.log.gene`, `host.log.1.gene` and `host.log.gene`, with log records rendered as typed console lines.

## Unresponsive workspaces and recovery

Stop and Restart wait ten seconds for control and shutdown. If the workspace lock is still held, the workspace shows as `unavailable` with its last diagnostics, the operation stops, and no replacement is started or deleted. Failures surface as `startup_failed`, `startup_timeout`, `control_timeout` or `unavailable` (`Workspace control is unavailable. Stop it externally and refresh; no replacement was started.`).

The manager has no forced termination. Stop the process with external tools, then refresh; once the lock is free the workspace shows `stopped` and Start works again.

> **Watch out:** do not signal the PID in `.gene-harness/owner`. A held lock plus a live PID does not prove that process owns the workspace, and a hand-started host may share its terminal's process group.

If `workspace_manager` is replaced badly or fails to activate, the manager uses its normal recovery interface, where `gene-harness --workspace ROOT restore workspace_manager` (or **Restore default** in the plugin manager) brings the built-in plugin back. Managed workspaces keep running throughout.

## The `WorkspaceHost` seam

A plugin that needs the manager's operations requires `workspaces/host` and resolves a `WorkspaceHost`:

```gene
(let manager (host .PluginHost:resolve "workspaces/host"))
manager/.WorkspaceHost:list
(manager .WorkspaceHost:operation "create" {^name "todo-app" ^port 8091})
(manager .WorkspaceHost:inspect "todo-app")
```

| Message | Purpose |
| --- | --- |
| `list []` | refresh statuses and return the snapshot |
| `snapshot []` | the last known snapshot without probing: `{^root ^workspaces_dir ^archive_dir ^workspaces [...] ^archived [...]}` |
| `inspect [id]` | one workspace with diagnostics |
| `operation [operation values]` | `create`, `restore`, `port`, `settings`, `rename`, `start`, `stop`, `restart`, `archive`; values carry `id`, `name`, `port` |
| `action [operation values]` | browser actions: `refresh`, `inspect` and every operation, plus `confirm_busy` and `confirm_dir`; refused outside a view action with `This action requires the Workspaces view.` |
| `open_link [id]` | returns a `BrowserTarget` reference with no credential |

`operation` never deletes: `delete` needs `action` from a view, with `confirm_dir` equal to the workspace directory. A plugin view opens a workspace by linking to the `workspace_open` UI link; only the authenticated HTTP host resolves the target to the workspace's real link ([UI](ui.md)). Calling the seam on a host that is not a manager fails with `This workspace is not an available manager.`

A workspace row has `id`, `name`, `dir`, `port`, `actual_port`, `status`, `message`, `pending_port`, `metadata_revision` (pass it as `^expected` to save settings without clobbering a concurrent edit), `confirmation` and `port_conflicts`.
