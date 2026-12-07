# The browser client

This chapter covers operating the Harness from its browser workspace: opening it, prompting the agent, answering questions, stopping or continuing a round, recovering from a disconnect, and moving between the conversation and plugin views. It also covers the sidebar, Spotlight (Cmd+K) and the Gene editor panel.

One host owns the workspace and serves every client; closing a tab leaves admitted rounds and commands running. The wire protocol is [Protocol](protocol.md); the component vocabulary a view is written in is [Web components](web_components.md).

## Open the client

Start the host, then open the connection link it prints. `link` prints it again later:

```text
examples/gene-harness/bin/gene-harness web --workspace /path/to/project
examples/gene-harness/bin/gene-harness --workspace /path/to/project link
examples/gene-harness/bin/gene-harness --workspace /path/to/project auth reset
```

The link carries an owner token kept in an owner-only file in the workspace state directory. The page exchanges it for an HttpOnly, `SameSite=Strict` cookie (one-year `Max-Age`) and a CSRF value, then removes the token from the URL. `auth reset` replaces the token, invalidates every client credential and closes authenticated streams; admitted work continues. Every authenticated client has full owner permissions. The host binds `127.0.0.1` and requires the CSRF value on every mutation ([Getting started](getting_started.md)).

> **Watch out:** a browser without a valid cookie shows "Connect to your local Harness", and the exchange answers `Client credential is unknown or was reset. Use gene-harness link to reconnect.` Run `link` again.

## The page layout

The page is one document with fixed regions that plugins fill through slots: the host bar (View picker, Show chat / Hide chat, connection status, Notifications, Recovery UI), the [sidebar](web_client.md#the-conversation-sidebar), one session tab per open conversation (each with its own stream, snapshot and cached transcript), the conversation header, the transcript with the Gene editor panel docked beside it, the composer, the [workspace panel](web_client.md#choose-a-workspace-view), and drawers for Notifications ([Notifications](notifications.md)) and Workspace status. Switching tabs keeps each tab's draft and transcript while background streams keep updating. With `--offline` the header reads `Command demo · no model`.

## Send a prompt

Type in the composer and press Enter; Shift+Enter inserts a newline. A leading `/` opens the command list and `//` sends a literal slash. A registered `/name` runs as an operator command, and an unknown name reports the closest match. While an input mode such as `/repl` or `/sh` is open, all composer input goes to that mode and **Leave** returns to chat ([Operator input](operator_input.md)).

Files attach with the picker, by dropping them on the composer, or by pasting an image (up to 10 MiB each). The prompt appears at once as a **User** message; a definite rejection removes it and keeps the draft, and an unknown outcome keeps it visible for [recovery](web_client.md#resolve-an-unresolved-submission). Drafts live in the tab's `sessionStorage`, one per conversation and workspace; separate tabs do not share them.

## Read a turn

Each turn groups **Request** (the items the model received), **Response** (its Gene code, highlighted when expanded) and **Output · live**. Speaker labels are **User** and **Agent**; a heading is `Turn N`, or `Turn N: <reply>` for an intermediate reply, and the final reply appears once under **Agent**, outside the last turn. Turns start collapsed. Cards, media, questions and errors appear inside the turn that produced them. [Cards attached to a final reply](cards.md#attach-a-card-to-the-final-reply) also appear below that reply's text. A normally completed round has no status line; paused, failed and stopped rounds keep one, and a failed turn offers **Edit and retry**. History opens on its latest bounded page with the first request always shown and **Load earlier messages** above it.

## Live output

Printed text appears in a collapsed **Output · live** disclosure inside the turn that printed it; output arriving after its turn ended is labeled **Late output**. It exists only in page memory: reloads, history paging and new tabs never restore it, while a reconnect or switching conversations keeps it. The page keeps at most 256 KiB per output and 4 MiB in total, dropping the oldest first. Values and exit status of `/run`, `/sh` and `/repl` are stored in the transcript and survive reload.

## Answer questions

A question batch shows each question with its recommended choice preselected, and nothing is submitted until the operator presses **Answer**. Free text, multiple selection, **Skip this question** and **Dismiss all** are supported; **Cancel round** ends the round. A submission is final for the batch: a saved answer can be retried with the same identity, and a conflicting re-answer is rejected. A question with a `^view` shows it instead of the default controls ([Cards](cards.md)); asking questions is in [Responses](responses.md).

## Cancel and continue

**Stop** cancels the running round and a running `/repl` or `/sh` input; slash commands still send during a round.

At a turn limit the round ends **paused** and the unsent request stays hidden; a progress check-in can pause earlier ([Decisions](decisions.md)). **Continue** admits a linked round with another normal turn budget, and **Continue until finished** continues across budgets until completion, input, failure or **Stop**. A continuation shows no new User bubble, and new user input supersedes an unclaimed pause.

## Stay connected

Each session tab has its own WebSocket stream, and the client validates the protocol version and a per-connection sequence on every frame. A gap, dropped frame or closed socket invalidates the stream: the tab shows `Reconnecting… Your draft is saved.`, rechecks `GET /api/v9/status` every 1.5 s, reconnects and fetches a fresh snapshot. A `stopped` frame disables the page and says whether the host is restarting under supervision; a supervised restart keeps the cookie and shows a `Harness restarted.` notice. A stopped browser cannot start the host.

> **Watch out:** after a host upgrade the page reports `Reload the page to use the current server version.` and stops interacting; reload it.

## Resolve an unresolved submission

A prompt, command, voice submission or conversation creation saves its request identity in `sessionStorage` before the POST. If the response is lost, the host bar offers a recovery button. Nothing is replayed automatically.

- **Resolve submission** / **Resolve** looks up the prompt's receipt by request id; **Resolve command** does the same for a command.
- **Forget unresolved command…** → **I checked; forget this request** drops the saved request after you inspect the conversation; it does not cancel or replay.
- **Unresolved conversation creation** → **I checked; allow new conversations** acknowledges that one may already exist.

A 404 receipt never unlocks submission by itself.

> **Why:** a lost response does not say whether the work ran, and replaying could run a command twice, so the operator decides after looking.

## Recovery UI

`/ui/default` (also the **Recovery UI** button) opens the standard interface for the selected conversation without plugin views, render callbacks, plugin styles or token overrides. **Return to workspace UI** leaves it and changes no shared setting. Use it when a plugin view or the sidebar fails to render; the plugin manager at `/plugins` is available the same way. A recovery host started with `--recovery` serves only plugin inspection and repair ([Plugins](plugins.md)).

## Choose a workspace view

A plugin view fills the application area (full) or docks beside the conversation; switching never starts a round, submits a command or saves a draft. Use the **View** picker: **Show chat** docks the current view beside the conversation, **Hide chat** makes it full screen, and **Classic Harness** alone unmounts the view and keeps its state. Dock side and width are tab-local. A URL destination such as `/?view=project_board&presentation=docked` wins over the tab's remembered choice.

A view can navigate with `(button ^key "develop" ^switch_view "project_board" ^presentation "docked" "Develop in Harness")`; `^switch_view "harness"` returns to Classic. `^presentation` is optional (the view's remembered or default one), invalid with `harness`, and a switch button cannot also carry a command, prompt or action.

> **Watch out:** a name that is not a registered view opens Classic Harness with `View <name> is unavailable. Opened Classic Harness.` Workspace views must also be enabled with `(ui_configure {^^enabled})` ([Plugin UI recipes](ui.md)).

## View state and drafts

Each tab keeps its conversation selection, selected view, presentation, filters and unsaved form values; only one plugin tree is mounted. Leaving a view keeps its state in memory and `sessionStorage`, and **Discard edits** clears only the current view's drafts. A save from another tab, a CLI command or a model function refreshes the visible view while keeping dirty fields; the drafts, keys and stale-save rules are in [Plugin UI recipes](ui.md). Session storage is recovery for the tab, not durable storage: if it fails, drafts stay in memory with a warning. Workspace settings supply defaults for fresh tabs; the picker and dock controls never call `ui_configure`.

## Where views come from

A view is a stateful `web_components` row (`slot "view"`, `view_state`, `state_version`, `actions`, `render`; the name `harness` is reserved), described in [Plugin UI recipes](ui.md). The host never pushes a rendered tree: the panel asks `POST /api/v9/ui/render` with the view's instance, revision, request sequence and `view_state`, and drops answers from an older instance, sequence, view revision or data revision. A `ui/state` frame invalidates the visible view when workspace data changes. A form or button `^action` is a *workspace action* with no conversation; each tab permits one unresolved mutation, and **Resolve action** and **Cancel action** (no rollback) appear in the action strip.

A render is leased, read-only and bounded (1 s / 32 MiB, scalar `view_state` of at most 16 KiB, a tree of at most 24 levels and 64 KiB). A failure keeps the last tree with actions disabled, and **Retry view** keeps drafts. Disabling the active plugin falls back to Classic Harness. A view with a compiled browser surface renders an empty keyed `data-outlet`, as the [editor view](web_client.md#the-editor-as-a-view) does.

## The conversation sidebar

The left panel is the `conversation_sidebar` component contributed by the bundled `sidebar` plugin. The host owns the hamburger button, the responsive layout and durable state; the plugin chooses what appears. `(disable_plugin "sidebar")` hides the panel without closing tabs or work, `enable_plugin` and `restore_plugin` bring it back, and recovery UI keeps host-owned navigation.

By default the list shows interactive and pinned conversations, most recently active first, and hides child (sub-agent) sessions; open a child from its delegation block in the parent transcript. Kind, status, trigger, text and date filters query the workspace's session index instead, and **Needs attention** lists sessions of every kind. Opening a session or admitting a new user round acknowledges its attention flag. **…** on a row offers **Rename**, **Delete** (with confirmation, removing child conversations too) and **Pin / Unpin**; a stale metadata edit fails instead of overwriting.

> **Watch out:** deleting a conversation with running work or pending questions fails: `Stop running work and answer or dismiss pending questions before deleting this conversation.`

## Replace the sidebar

A replacement is one `web_components` row whose name and slot are both `conversation_sidebar`, with a static `^view` or a bounded `^render`. It does not use `view_state`, so it works while workspace views are disabled. `(host_widget ^name "...")` mounts one host control group (`brand`, `new_conversation`, `filters`, `attention`, `conversations`, `extensions`, `workspace_tools`; each once, no children); see [Web components](web_components.md).

```gene
(host .PluginHost:contribute "web_components"
  {^name "conversation_sidebar" ^slot "conversation_sidebar"
   ^view (quote (div ^class_name "sidebar_content"
     (host_widget ^name "new_conversation")
     (host_widget ^name "conversations")))})
```

Publish it from a plugin with id `sidebar` using `(register_plugin ^^replace "sidebar" source)`. Omitted controls stay parked and keep their handlers. Put `sidebar_content` on the root so the list scrolls. `restore_plugin` brings back the bundled layout; the host never restores an overridden one on its own.

> **Watch out:** a second `(host_widget ^name "filters")` fails with `duplicate sidebar widget filters`; a widget in another slot fails with `host_widget is only available in conversation_sidebar`; registering without `^^replace` fails with `profile plugin sidebar already exists; use ^^replace`.

## Search with Spotlight

Spotlight is the bundled `spotlight` plugin: a **Search ⌘K** button and a Cmd+K (Meta+K) shortcut open a compact search dialog from the conversation or any view. It finds conversations, views, **Help**, **Change theme…**, **New conversation**, **Needs attention**, **Triggers**, **Plugins**, **Restart Harness** and **Stop Harness**. Ordinary queries never submit a prompt or evaluate code.

Up / Down move the highlight, Enter activates it, Cmd+Alt+1–9 activates the first nine results, and Escape returns from the theme choices to search, otherwise dismisses. **Restart Harness** and **Stop Harness** need a second selection of the same result, so one Enter cannot stop a workspace. The dialog is modal and result order is frozen until the query changes or **Refresh**. Disabling `spotlight` removes the launcher; recovery UI omits it.

## What Spotlight searches

Conversation results come from `GET /api/v9/search/sessions?q=…&limit=50`, which searches indexed workspace metadata independent of the sidebar's filters, including automated and child sessions. Local entries (actions, views, `/help`, `/theme`) match titles and aliases and take up to nine rows of the merged list.

A query is at most 256 bytes and returns at most 50 results; each record contributes the first 512 bytes of its title and 4096 of its first request, and a search stops after 20,000 records or 150 ms. Titles match exactly, by prefix or word, with bounded typo tolerance; first-request text matches as a substring. No transcripts or plugin state are loaded. A work limit, a changed index or a failed source shows `Search is incomplete. Refresh to try again.` Spotlight is a compiled browser contribution (`browser_clients`), the same mechanism as the [editor view](web_client.md#the-editor-as-a-view) ([Registries](registries.md)).

## The Gene editor panel

The bundled `editor` plugin serves the editing routes, and the host docks an editor panel beside the transcript. A `/view path:from-to` result for a `gene` file shows **Open in Gene editor** while the plugin is `ready`; the panel opens that path and range and reads the file itself, so nothing is submitted to the conversation. **Close** disposes the mount but keeps the draft.

Drafts are written on every edit to session storage under `gene-harness/editor-draft/<slot>/<document>`; a draft above 256 KiB or a storage failure stays in tab memory with a warning. A restored draft older than the saved file says so and offers a comparison; the newer revision is never adopted silently. **Attach selection** verifies the selected UTF-8 byte range against the saved revision and stages a message naming path, range and revision; **Attach draft** stages the text on screen, labeled as a draft. The **Logs** tab shows the host log with **Attach log** ([Logging](logging.md)).

Without the `gene-viewer` helper (next to the Gene executable, then on `PATH`) analysis and formatting answer `{ok false, unavailable true}`: the textarea stays and analysis features are hidden. When the plugin leaves `ready` the panel shows **Editor unavailable** and keeps the draft.

## Save and conflicts in the editor

The editor uses owner routes under `/api/v9/p/editor`, behind the same-origin, owner-cookie and CSRF checks: `GET /document?path=REL` (text with LF and no BOM, SHA-256 `revision`, `line_endings`, `bom`, `readonly`; invalid UTF-8 answers 422), `POST /save` (`{path, text, base_revision, line_endings, bom}`), `POST /selection` (`{path, revision, start_byte, end_byte}` answers the exact text, or `{changed true}`) and `POST /analyze` / `POST /format` (`gene-viewer --machine`).

A save runs inside `with_patch_gate`, the gate agent patches use, and reads the file only after taking it, so a patch that landed meanwhile becomes a conflict, not a lost update. A symbolic link is followed and kept, and the file mode is preserved.

- A submission whose bytes already equal the file succeeds without writing, so retrying after a lost response is safe.
- A different `base_revision` answers 409 with the current text and revision; the editor keeps the draft and offers **Compare with saved version**.
- A changed line-ending style or BOM is a conflict (`encoding_changed`). Mixed line endings open read-only, and a save answers `mixed line endings; this file is opened read-only`.
- Selection offsets are byte offsets into the editor's LF text; a range off UTF-8 boundaries answers 400.

## The editor as a view

The `editor` plugin also publishes a view-scoped browser client (`editor_view`, `^scope "view"`) and a `web_components` view of the same name, **Gene editor**, with a file picker and Source / Logs tabs. Path, tab and log cursor are scalar view state, so switching views restores the file and the log cursor.

```gene
`(div ^class "editor_view_outlet" ^data-outlet "editor_view" ^key "editor_view_outlet")
```

The host keeps that DOM node across view-tree updates and mounts the named client in it with the view identity and `view_state` on `root/harness_bridge`; the client is disposed when the outlet disappears, the view or workspace changes, or the contribution is replaced or disabled.

> **Watch out:** a view naming a missing browser contribution fails with `view outlet requires an enabled browser contribution editor_view`, and `data-outlet` without a `^key` fails with `data-outlet requires a stable key`.

## Keyboard shortcuts

Shortcuts are `keyboard_actions` rows with default chords written as event codes (physical keys): `composer/send` Enter, `composer/close_commands` Escape, `view/toggle_bar` Ctrl+Shift+Digit0 (show or hide the host bar; recovery UI always shows it), `view/toggle` Ctrl+Shift+Space (full and docked, or back from Classic alone), `view/harness` Ctrl+Shift+Digit1 (Classic alone) and `view/open_2` … `view/open_9` Ctrl+Shift+Digit2 … Digit9 (the view at that picker position). Repeated and composing key events are ignored.

Rebind an action in Settings, or with `(workspace .bind_key "view/toggle" "Ctrl+Shift+KeyK" ^expected digest)`; overrides live in the workspace-only `keyboard_bindings` setting ([Settings](settings.md), [Objects](objects.md)). A plugin adds a shortcut with a `keyboard_actions` row ([Registries](registries.md)).

