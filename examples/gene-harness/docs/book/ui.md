# Plugin UI recipes

This chapter walks through building a workspace UI as an ordinary plugin: a first complete view, forms, browser drafts, safe durable saves, publication and checking, and configuration. After it you can ship a small stateful view whose buttons and forms call plugin functions, edit records without losing work, and verify and recover it.

A workspace view is a `web_components` row with `^slot "view"`, a `^view_state` map and a list of `^actions`. The host renders it on the server as validated data, the browser draws it and keeps the user's drafts, and a form submission calls a plugin function with a durable receipt. The element vocabulary, slots, styling and validation rules are in [Web components](web_components.md), `(doc "harness/web_components")`; this chapter is the workflow around them. Plugin shell and publication are in [Plugins](plugins.md), `(doc "harness/plugins")`. Chapter ids are `harness/` plus the file name, never nested under this chapter.

The shipped example, `(doc "harness/ui/example")`, is a larger version of everything below: a task list with filter, selection and an editor with revisions.

## Quickstart

Save this counter as `counter.gene` in the workspace, publish it, then run the smoke check. The first block is a complete plugin: durable state, three functions, one view with buttons and a form, and a docs row.

```gene
(mod plugin @interfaces {^core "gene-harness/PluginHost:3"}
  (import Plugin PluginHost ^from "src/plugin_api.gene")

  (fn current_count [host] : Int
    (let state (?? host/.PluginHost:state {^count 0}))
    state/count)

  (fn save_count [host, value : Int] : Int
    (host .PluginHost:update_state {^count value})
    value)

  (fn init [descriptor]
    (Plugin ^id "counter" ^requires ["ui/state_lock"]
      ^provides [["functions" "counter_get"] ["functions" "counter_add"]
                 ["functions" "counter_set"] ["web_components" "counter"]
                 ["docs" "counter/usage"]]
      ^activate (fn [host]
        (let with_state_lock (host .PluginHost:resolve "ui/state_lock"))
        (host .PluginHost:contribute "functions"
          {^name "counter_get" ^doc "Read the saved counter."
           ^tags ["counter"] ^docs ["counter/usage"]
           ^fn (fn [] (current_count host))})
        (host .PluginHost:contribute "functions"
          {^name "counter_add" ^doc "Add an integer amount to the saved counter."
           ^tags ["counter"] ^docs ["counter/usage"]
           ^fn (fn [^amount amount : Int = 1]
             (with_state_lock "counter" (fn []
               (save_count host (+ (current_count host) amount)))))})
        (host .PluginHost:contribute "functions"
          {^name "counter_set" ^doc "Set the counter from a numeric text field."
           ^tags ["counter"] ^docs ["counter/usage"]
           ^fn (fn [^value value : Str]
             (let parsed ($parse/parse_int value))
             (with_state_lock "counter" (fn [] (save_count host parsed))))})
        (host .PluginHost:contribute "web_components"
          {^name "counter" ^slot "view" ^title "Counter"
           ^view_state {} ^state_version "1"
           ^actions ["counter_add" "counter_set"]
           ^render (fn [context]
             (let count (current_count host))
             `(section ^key "counter" ^class_name "web_card"
                (h2 "Counter")
                (p ^role "status" ^aria_label "Current count" %($to_str count))
                (button ^key "increase" ^action "counter_add" ^args {^amount 1} "Increase")
                (button ^key "decrease" ^action "counter_add" ^args {^amount -1} "Decrease")
                (form ^key "set-count" ^action "counter_set"
                  (label "Count"
                    (input ^key "count-value" ^field "value" ^type "number"
                      ^value %($to_str count) ^^required))
                  (button ^key "set-submit" ^type "submit" "Set count"))))})
        (host .PluginHost:contribute "docs"
          {^name "counter/usage" ^summary "Saved counter, buttons and numeric form."
           ^tags ["counter" "ui"]
           ^text "Choose Counter in the View picker. Increase/Decrease change the saved value. Set count parses the numeric field. counter_get reads it; counter_add accepts named amount; counter_set accepts named value as text. The saved value survives reload and restart."})))))
```

Publish it from the next response, then enable workspace views:

```gene
(let contents ($fs/read_text "counter.gene"))
(let forms (($parse/read_all contents) -> $into []))
($assert (== forms/.size 1) "A plugin file must contain one complete module.")
($assert (== ($head forms/0) (quote mod)) "Keep the outer mod form around all declarations.")
(ui_configure {^^enabled})
(append_prompt "plugin"
  (register_plugin "counter" contents))
(Outcome ^prompt "Inspect publication feedback, then run the counter smoke check."
  ^reply "I saved the counter source and submitted its plugin for publication.")
```

The next request carries `[N.plugins]` (`counter: active (revision 1)`) and `[N.ui]`, an outline of the new view. Then call the same functions the buttons call, and preview the view:

```gene
(let before (counter_get))
(let failure
  (try
    ($assert (== (counter_set ^value "10") 10))
    ($assert (== (counter_add ^amount 2) 12))
    ($assert (== (counter_add ^amount -1) 11))
    ($assert (try (counter_set ^value "oops") false catch Error true))
    ($assert (== (counter_get) 11))
    nil
  catch Error $err))
(counter_set ^value ($to_str before))
($assert ($absent? failure) ($to_str failure/message))
(ui_configure {^^enabled ^default_view "counter"})
(let preview (ui_preview "counter"))
($assert ($absent? preview/error) ($to_str preview))
(Outcome ^^done
  ^reply "The counter actions and view preview pass. Select Counter in the View picker to try its buttons and form.")
```

> **Why:** the state lock serializes the read-check-write of concurrent actions and plugin replacements ([Revisions](ui.md#revisions)). A form field arrives as a string, so `counter_set` parses it; the `^field "value"` name matches the function's named argument.

> **Watch out:** the file holds one `(mod plugin ...)` form with an inert top level; `(const ...)` there is rejected ([Plugins](plugins.md)). A server preview proves the tree, not clicks: select **Counter** in a browser to try the buttons and form, and reload to check that the count persists.

## Forms

A form submission calls an action function with the field values as named arguments. The fragment sits inside a view's `render`; `selected` is a saved record:

```gene
`(form ^key %$"edit-${selected/id}" ^action "board_save"
   ^args %{^id selected/id ^revision selected/revision}
   (label "Title"
     (input ^key %$"title-${selected/id}" ^field "title" ^value %selected/title ^^required))
   (label
     (input ^key %$"checked-${selected/id}" ^type "checkbox"
       ^field "safety_checked" ^checked %selected/safety_checked)
     "Safety review complete")
   (label "Notes"
     (textarea ^key %$"notes-${selected/id}" ^field "notes" ^rows "4" ^value %selected/notes))
   (button ^type "submit" "Save task"))
```

`board_save` receives `title`, `safety_checked` and `notes` together with `id` and `revision` as named arguments. The function must be listed in the row's `^actions` and registered as a `functions` or `ui_actions` row; it declares matching named parameters (`^title title : Str`).

- Text and number inputs produce strings, a checkbox produces a Bool. Parse numbers in the action.
- Use the exact field names, underscores included. Labels may differ.
- Put the **saved** record revision in `^args`, never a fixed value, so a stale save can be detected ([Revisions](ui.md#revisions)).
- A textarea takes `^value`, or plain text children as its initial value; an explicit `^value` wins.
- Build option lists first: bind computed labels and lists to variables, then splice quoted nodes with `%options...`. An unbound call inside a quoted tree is data, not evaluated.
- `state` controls (browser filters, selection) and `field` controls (submitted values) are separate: a control cannot be both.

> **Watch out:** the validator refuses ambiguous trees with `interactive controls and forms require stable keys`, `view keys must be nonempty and unique`, `draft fields must belong to a form`, `duplicate form field`, `nested forms are unsupported` and `a control cannot be both a draft and view state`. A view that names an action it did not declare fails with `Undeclared view action board_save.`, and one whose action function is not registered with `Missing action function board_save.`. The full control rules are in [Web components](web_components.md).

## Drafts

View state is browser-owned scalar data that selects what the view shows, and a draft is what the user has typed but not saved. Declare the state on the row; the host passes the current values as `context/view_state`:

```gene
(host .PluginHost:contribute "web_components"
  {^name "project_board" ^slot "view" ^title "Project board"
   ^view_state {^filter "" ^selected ""} ^state_version "1"
   ^actions ["board_save"]
   ^render (fn [context]
     `(section ^key "board"
        (input ^key "filter" ^state "filter" ^value %context/view_state/filter
          ^placeholder "Find a task…")
        (button ^key "select-welcome" ^state "selected" ^value "welcome" "Open welcome")))})
```

A `state` control writes its value (an input its text, a checkbox a Bool, a button its `^value`) into the named `view_state` field and the view renders again. A selected string such as `selected` can route between a roster (`""`) and an editor (a record id); the query stays while the user moves between them.

- Only scalar values (`Str`, `Bool`, `Int`, `Float`, nil), at most 16 KiB. A preview with an undeclared field fails `Unknown view-state field nope.`, and a value of another type `Wrong type for view-state field filter.`.
- The browser keeps view state and field drafts in its own storage, per workspace, view name and `state_version`. Controls with the same `^key` keep their unsaved value, focus and selection across redraws, navigation and reload. Switching records needs entity-specific keys (`title-${id}`), so each record keeps its own draft.
- A successful save clears the submitted form's drafts (unless the user changed the form meanwhile). A failed save keeps them.
- The host bar's **Discard edits** clears every draft of the current view and reloads saved values. It does not reset view state, and it is not per form.
- Change `^state_version` only when the meaning of the view state changes. The browser then starts from the declared defaults and shows `This view changed its state format. Earlier drafts are kept separately.`

> **Watch out:** a draft is stored under its control key. Alternating key suffixes does not delete drafts: returning to an old key resurrects the old draft. `ui_preview` cannot test draft behavior; test repeated navigation and discard in a real browser.

## Revisions

A save that can race another editor reads the current record, checks the revision the form carried, and writes the new revision, all inside the state lock. Declare the requirement and resolve the lock in `activate`:

```gene
(type BoardError : Error)

(Plugin ^id "project_board" ^requires ["ui/state_lock"] ...
  ^activate (fn [host]
    (let with_state_lock (host .PluginHost:resolve "ui/state_lock"))
    (host .PluginHost:contribute "functions"
      {^name "board_save" ^doc "Save a task with its expected revision."
       ^fn (fn [^id id : Str, ^title title : Str? = nil, ^revision revision : Str = ""]
         (with_state_lock "project_board" (fn []
           (let current (?? (/tasks host/.PluginHost:state) []))
           (let task ($first ($filter current (fn [item] (== item/id id)))))
           (if ($absent? task) (fail (BoardError ^_msg "Task no longer exists.")))
           (if (!= revision task/revision)
             (fail (BoardError ^_msg "Task changed. Reload the task before saving.")))
           (let saved {^id id ^title (?? title task/title)
                       ^revision ($to_str (+ ($parse/parse_int revision) 1))})
           (host .PluginHost:update_state
             {^tasks ($map current (fn [item] (if (== item/id id) saved else item)))})
           saved)))})))
```

- Use the same lock key for every writer of the data: model-called functions, UI actions and imports all go through one save path. The runtime owns the lock across plugin replacements.
- A mismatched revision fails without overwriting the saved record. The action's receipt is `failed` with the error message as `display`, and the browser shows it and keeps the draft. Tell the user how to recover: **Discard edits** loads the current values.
- Increment the record revision on every meaningful write. Invalidate reviews or approvals when the content they covered changes, by your product policy.
- Render callbacks only read state. A render has a one-second, 32 MiB budget and cannot write durable state.
- Durable plugin state defaults to the workspace; pass `^session` to `PluginHost:state` and `update_state` only for per-conversation data ([Plugins](plugins.md)).
- `PluginHost:update_state` replaces the whole value. Preserve fields such as ID counters when saving an edited list. Verify an add → edit → add sequence and check that the view still renders distinct keys.

A plugin raises its own error type for domain failures, as `BoardError` above, rather than `(fail "text")`.

## Publication

A UI plugin is published with `register_plugin`, previewed, exercised through its functions, and finally tried in a browser. Publication is queued until the turn ends, and the turn continues so you read the result:

1. Save the module and call `(register_plugin "id" source)` (add `^^replace` for an id that exists). See [Plugins](plugins.md) for the allowed source.
2. Read the next request. `[N.plugins]` reports `active` or `quarantined` with the error. With workspace views enabled, `[N.ui]` holds a bounded outline of each published stateful view (at most 8 views, 12 KiB in all, truncated nodes marked), or its render error. An absent outline does not mean ordinary slots failed.
3. After `[N.plugins]` reports `active`, use `(ui_configure {^^enabled ^default_view "name"})` to select the published view, or `(ui_configure {^^enabled})` to enable views without selecting one ([Configuration](ui.md#configuration)). Use the registered view name, which can differ from the plugin id.
4. `(ui_preview "name" {^filter "ready"})` renders the full validated tree for the supplied view state, or returns `^error`. Preview the roster, a selected editor, the empty results and each filter. It fails `Workspace views are disabled.` while views are off.
5. Call the action functions with invalid input, stale revisions and review gates. Action functions are ordinary functions, so call them directly in a response.
6. Verify clicks, form submission, retained drafts, focus, discard, layout and reload in a browser. A server preview cannot prove them; report which checks ran if no browser is available.
7. Try a reload, a restart and the recovery page ([Configuration](ui.md#configuration)).

`(ui_preview name state)` returns `{^name ^title ^slot ^revision ^view ^data_revision ...}` or the same map with `^error`. A replacement keeps the saved records; keep entity ids and keys stable.

Check `preview/error` before reporting a successful render. Verify durable data through the plugin's read function after a reload or restart. `inspect_plugin` reports metadata, and `(workspace .sessions)` returns records. Use `workspace/root` for filesystem operations.

Use `(discover "" ^kind "web_components")` to find the exact names of published views and panels. Use `(discover "ui_configure" ^kind "functions")` or `(discover "inspect_plugin" ^kind "functions")` for Harness functions. `$docs/search` searches Gene's book and standard library.

> **Watch out:** selecting a new view before calling `register_plugin` can fail with `View not found` and stop the turn before registration runs. Submit the plugin, read the publication result on the next turn, then configure or preview it. `(ui_configure {^^enabled})` can enable views without selecting a new one.

### Action receipts

Every form or button action has a durable workspace receipt and creates no conversation. Domain failures are not sent to the model automatically. Read them on request:

```gene
(ui_action_receipts ^view "project_board" ^status "failed" ^limit 10)
# {^records [{^input_id ^status ^display ^output ...}] ^before 0 ^metadata {...}}
```

Filters are `^view`, `^status`, `^input_id`, `^limit` (1 to 100, default 25) and `^before`, the cursor a previous result returned (`0` when there are no more). A status is `accepted`, `running`, `done`, `failed`, `cancelled` or `interrupted`; an action that was running at a host restart becomes `interrupted` with `Action interrupted by host restart. Effects may have occurred; it was not replayed.`. Check a receipt's `revision` and `function_revision` before repairing a plugin that may already have changed.

> **Watch out:** `Receipt limit must be 1–100 and cursor nonnegative.` for a bad `^limit` or `^before`. Receipts of older generations are pruned, after which a lookup fails `No retained receipt exists. The action's outcome may be unknown.`

## Configuration

`ui_configure` enables workspace views and sets the defaults a fresh browser tab opens with. It is the baseline function of the Workspace UI plugin (`ui_experiment`, `src/builtin/workspace_ui.gene`); `ui_preview` and `ui_action_receipts` come with it.

The example below assumes the `project_board` view is already published. For a new view, follow [Publication](#publication) first.

```gene
(ui_configure {^^enabled ^default_view "project_board" ^layout "panel"
  ^panel "project_board" ^side "left" ^width 45
  ^tokens {^light {^accent "#27645b"} ^dark {^accent "#7fc4b8"}}})
```

Each call changes only the keys it names and returns the saved settings; `(ui_configure {^^enabled})` keeps an existing layout and tokens.

| Key | Value |
| --- | --- |
| `enabled` | `true` lists the workspace's views; `(ui_configure {^!enabled})` turns them off without deleting records |
| `default_view` | A registered view name, or `harness` for the classic conversation alone. Wins over `layout` and `panel` |
| `layout` | `chat` (default) or `panel` |
| `panel` | The view `layout "panel"` docks beside the chat |
| `side` | `left` (default) or `right` |
| `width` | Integer 25 to 70 (default 50) |
| `tokens` | `{^light {...} ^dark {...}}`; a supplied map replaces the whole override map, `^tokens {}` clears it |

- The View picker, Show/Hide chat, dock side and width are per tab and never call `ui_configure`. The defaults apply to a tab that has no choice of its own. A view row opens full screen unless its `default_presentation` or the `panel` setting says docked; the `panel` slot docks by default.
- A color role takes a six-digit hex color and a component token the view's plugin declared takes any CSS value; token declarations and the light/dark rules are in [Themes and appearance](theming.md).
- Appearance (theme, mode) is a per-browser preference, not part of `ui_configure`.

> **Watch out:** `Panel width must be 25–70 percent.`, `Unknown UI layout.`, `Panel side must be left or right.`, `Theme overrides require light/dark mode maps.` (a flat token map), `Theme colors must be six-digit hex colors.` and `Unknown theme token nope.` are the refusals; nothing is saved when one occurs.

### Recovery page

`/ui/default` opens the standard interface with no plugin views, render callbacks, token overrides or plugin styles, and **Return to workspace UI** leads back. Use it when a plugin view cannot render ([Web client](web_client.md)).
