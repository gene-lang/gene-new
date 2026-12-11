# Web components

This chapter defines the contract for UI that a plugin adds to the Harness browser page through the `web_components` registry: the row, the slots, the render context, the element vocabulary, forms, styling, and the limits. After it you can contribute a component, put it in the right place, make it react to state, and know why the host refuses a tree.

A component is data, not markup. A plugin returns a tree of quoted Gene nodes, the host validates it, and the browser builds DOM from the validated tree. A plugin never ships HTML or JavaScript for a component. Executable browser code is a separate contribution ([Ship client code](web_components.md#ship-client-code)). Response code can place the same vocabulary inline as [cards](cards.md), and workspace views with state and saved drafts are covered by [UI](ui.md).

## Add a component

Contribute a row to `web_components` from a plugin's `activate`. A static component gives `view`:

```gene
(host .PluginHost:contribute "web_components"
  {^name "quick_actions" ^slot "composer"
   ^view (quote
     (section ^class_name "web_card"
       (h3 "Next step")
       (p "Inspect the project or draft a focused request.")
       (div ^class_name "web_actions"
         (button ^command "/help" "Commands")
         (button ^prompt "Review the project and suggest the next improvement." "Draft a review"))))})
```

A dynamic component gives `render`, a function of the [context](web_components.md#render-context-and-state) that returns the tree:

```gene
(host .PluginHost:contribute "web_components"
  {^name "counter" ^slot "sidebar"
   ^render (fn [context]
     (let state (?? host/.PluginHost:state {^count 0}))
     `(section ^class_name "web_card"
        (h3 "Counter")
        (strong ^class_name "web_metric" %state/count)
        (button ^command "/count" "Add one")))})
```

| Field | Rule |
| --- | --- |
| `name` | Lowercase letter first, then lowercase letters, digits and `_`, at most 80 characters. `harness` and `theme` are reserved. Unique across the workspace. |
| `slot` | One of the [slots](web_components.md#choose-a-slot). |
| `view` or `render` | Exactly one. `render` must be callable. |
| `style`, `style_scoped` | Optional CSS, see [Add CSS](web_components.md#add-css). |
| `tokens` | Optional theme-token declarations, see [Add CSS](web_components.md#add-css). |

The row follows the same lifecycle as every registry row: it belongs to the plugin that contributed it, it is published when the turn closes, disabling or removing the plugin removes it, and restart rebuilds it. See [Registries](registries.md) and [Plugins](plugins.md) for the plugin shell around `activate`.

> **Watch out:** a second contribution with an existing name fails with `registry web_components key counter already exists`. Pick a unique name, or replace deliberately with `PluginHost:replace_contribution`.

## Choose a slot

A slot is a place in the page. Additive slots take many components; replacement slots take one component whose `name` must equal the slot.

| Slot | Place | Kind |
| --- | --- | --- |
| `sidebar` | Panels above the conversation list | additive |
| `toolbar` | Compact components below the page heading | additive |
| `composer` | Above the composer and its questions | additive |
| `composer_actions` | In the composer's action row | additive |
| `status` | Panels in the workspace status drawer | additive |
| `welcome` | Replaces the empty-conversation view | replacement |
| `status_summary` | Replaces the model/profile summary in the status drawer | replacement |
| `conversation_sidebar` | Replaces the whole conversation sidebar layout | replacement |
| `view` | A full-screen or docked workspace view (`panel` is an alias with docked default) | stateful, see [UI](ui.md) |
| `settings_section` | A section inside a Settings group | see [Settings](settings.md) |

A `conversation_sidebar` tree places the host's own widgets with `(host_widget ^name "filters")`, one use per name, no children, no other attributes. The names are `brand`, `new_conversation`, `filters`, `attention`, `extensions`, `conversations`, `workspace_tools`. `host_widget` is rejected in every other slot.

> **Watch out:** a `welcome`, `status_summary` or `conversation_sidebar` row named anything else fails with `replacement component name must equal its slot`. Removing a replacement restores the built-in view.

## Render context and state

A `render` function receives one immutable context map:

| Key | Value |
| --- | --- |
| `session_id` | The selected conversation's id, or `""` when none is selected |
| `session` | That conversation's record, or nil |
| `round` | Its current round, or nil |
| `workspace` | The workspace root |
| `model` | The selected model: `provider`, `model`, optional `effort` |
| `sessions` | Every conversation record: `id`, `title`, `kind`, `status` and activity metadata |
| `view_state` | Only in a stateful `view`: the browser's current view state |

Compare `status` with exact strings such as `running`, `waiting`, `failed` and `done`.

Keep durable data in plugin state and read it in `render`. `PluginHost:state` and `PluginHost:update_state` use workspace state by default; pass `^session` for per-conversation state:

```gene
(let mine (?? (host ^session context/session_id .PluginHost:state) {^notes []}))
```

Every status snapshot the browser receives carries freshly rendered slot components, so a render reflects the state at that moment. A tree is data, so a new tree replaces the old DOM and its handlers.

A render has a one-second, 32 MiB budget. Do synchronous reads and return the tree. If a callback needs child tasks it must own them in an explicit `scope` inside the callback. A render that raises, panics or runs over budget is reported as that component's `error`. The component is not shown, and the rest of the UI keeps working. A failing replacement leaves the built-in view in place.

> **Watch out:** a render in a stateful `view` that writes durable state raises `UI render callbacks cannot write durable Harness state.`. Writes belong in commands and actions.

## Elements and attributes

The host admits a fixed vocabulary; anything else fails validation.

- **Elements:** `div`, `section`, `p`, `h1`–`h6`, `span`, `strong`, `small`, `em`, `ul`, `ol`, `li`, `button`, `a`, `details`, `summary`, `pre`, `code`, `progress`, `hr`, `br`, `img`, and `icon`.
- **Attributes:** `class` or `class_name`, `title`, `role`, `aria_label`, `type`, `href`, `target`, `mode`, `tabindex`, `value`, `max`, `open`, `disabled`, `command`, `prompt`, `switch_view`, `presentation`, `src`, `alt`, `width`, `height`, `columns`, `inset`, `chord`, `data-outlet`, and the ARIA state attributes `aria_selected`, `aria_expanded`, `aria_controls`, `aria_modal`, `aria_labelledby`, `aria_describedby`, `aria_disabled`.

Underscores in attribute names become hyphens in the DOM. Attribute values are scalars. `true` renders an empty attribute and `false` or nil omits it, so write ARIA state as the strings `"true"` and `"false"`. Text, including user-supplied strings, becomes DOM text, never markup.

- `a ^href` takes a local path (`/...`), a fragment (`#...`), or an `https://` URL. Anything else, including `//host` and `javascript:`, is refused.
- `a ^target` is `_self` or `_blank`; `_blank` links get `rel="noopener"`.
- `(icon ^name "close")` draws a theme icon ([Themes and appearance](theming.md)). Give an icon-only button an `aria_label`.
- `^mode "light"` or `^mode "dark"` renders that subtree in the chosen mode.
- `(code ^chord "Ctrl+KeyK")` (also `span`, `strong`, `small`) with no children shows the chord in the platform's notation.
- A tree can also be written as maps: `{^tag "p" ^props {^class "x"} ^children ["hi"]}`.

A tree is at most 24 levels deep and 64 KiB as JSON.

Evaluate conditions and loops before building a quoted view. Splice their results into the tree. For optional children, splice an empty list when there is nothing to show:

```gene
(let unread [])
(let empty_message (if (unread .empty?) [(quote (p "No unread books."))] else []))
`(section (h2 "Reading Queue") %empty_message...)
```

> **Watch out:** an unknown element, attribute or an inline `^style` fails with `unsupported web component element script` or `unsupported web component attribute style`. An attribute message lists the allowed attributes, and every message ends with a pointer to this contract. Use the shared classes or a `style` on the row instead.

## Buttons: commands, prompts, navigation

A button carries exactly one action:

| Attribute | Effect |
| --- | --- |
| `^command "/help"` | Submits that slash command like a typed command. The text must start with `/`. |
| `^prompt "..."` | Stages the text in the composer. The user decides when to send. |
| `^switch_view "name"` | Opens a workspace view. `"harness"` selects the classic conversation. `^presentation "docked"` or `"full"` is optional and invalid on `harness`. |

`command` and `prompt` buttons are disabled while the page is disconnected or sending. Components do not replace authentication, recovery or cancellation controls. `command`, `prompt` and `switch_view` work only on a `button`; combining two of them fails with `a component button needs one action`.

A command handler is a `commands` row; it receives `ctx/raw` (the text after the command name) and `ctx/session` (the conversation id) and returns a `CommandResult` with `^display`. The `counter` component above pairs with `/count` that way; [Plugins](plugins.md) covers command rows.

## Style with shared classes

Plain elements and the shared classes need no CSS of your own; they follow the active theme in light and dark mode.

| Class | Use |
| --- | --- |
| `web_card` | Bordered card with spaced headings and paragraphs |
| `web_stack`, `web_row`, `web_spread` | Vertical stack, wrapping row, row with items pushed apart |
| `web_grid` | Responsive grid of equal columns |
| `web_tight`, `web_loose` | Smaller or larger gap on a stack, row, spread or grid |
| `web_actions` | Button group |
| `web_badge`, `web_badge_danger`, `web_badge_success` | Status chip |
| `web_notice`, `web_notice_error`, `web_notice_success` | Notice with a status rule |
| `web_metric`, `web_muted` | Large number; supporting text |
| `web_danger_text`, `web_success_text` | Status-colored text |
| `web_table_compact` | Denser table cells |
| `web_field` | Label, control, help and error |
| `web_tabs` | Tab controls and the selected state |
| `web_split`, `web_scroll_x` | Wrapping panes; a scrolling region for wide content |
| `web_dialog`, `web_dialog_panel` | Dialog backdrop and its raised panel |
| `web_listbox` | `role="option"` rows and their `aria-selected` state |
| `web_primary`, `web_secondary`, `web_danger` | Button variants: filled, quiet, destructive |

```gene
(quote
  (section ^class_name "web_card"
    (div ^class_name "web_spread"
      (h3 "Deploys")
      (span ^class_name "web_badge web_badge_success" "Healthy"))
    (p ^class_name "web_muted" "Last run 4 minutes ago.")
    (div ^class_name "web_actions"
      (button ^class_name "web_primary" ^command "/deploy" "Deploy")
      (button ^class_name "web_secondary" ^prompt "Summarize the last deploy." "Explain"))))
```

Headings, paragraphs, lists, links, code, preformatted text, rules, progress bars, forms and tables get theme defaults. A custom widget (`web_listbox`, `web_tabs`) still implements its own keyboard and accessibility behavior. A modal dialog in a stateful view gets its keyboard behavior from the host; see the modal dialogs part of [Keyed controls and forms](#keyed-controls-and-forms).

## Add CSS

When a view needs presentation the host does not provide (column widths, sticky headers, chart layout), put `$css` node data in the row's `style`:

```gene
(import $css/[css decl rule])

(host .PluginHost:contribute "web_components"
  {^name "sheet" ^slot "view" ^title "Sheet" ^view_state {} ^render render_sheet
   ^style (css
     (rule ".sheet_grid" (decl display "grid") (decl grid_template_columns "12rem repeat(6, 1fr)"))
     (rule ".sheet_grid > .header" (decl position "sticky") (decl top 0) (decl background "var(--surface)")))})
```

The host scopes the style to the component with `$css/scoped`, labeled `plugin_<name>`, so selectors match only inside it. `^!style_scoped` renders the rules page-wide. Scoping prevents accidental collisions; it is not isolation, and plugins are trusted code. The browser mounts the style as a `<style>` element while the component exists. Replacing the row replaces it, removing the plugin removes it, and the safe UI (`/ui/default`) omits it. A style that `$css/render` rejects fails the contribution with `web component style could not be rendered: ...`, and one over 64 KiB with `web component style exceeds 64 KiB`.

Read theme tokens (`var(--ink)`, `var(--surface)`, `var(--accent)`, `var(--danger)`) so the view follows light and dark mode. To let a theme restyle your own structure, declare component tokens on the row and read them with a role fallback; [Themes and appearance](theming.md) covers both.

## Keyed controls and forms

Only a stateful `view` row (one with `view_state`), and the Settings sections it embeds, may render forms and controls; every other slot rejects them with `unsupported web component element form`. A control needs a `key`, and a form submission calls a function the row lists in `actions`.

```gene
`(form ^key %$"edit-${selected/id}" ^action "desk_save"
   ^args %{^id selected/id ^revision selected/revision}
   (label "Job title"
     (input ^key %$"title-${selected/id}" ^field "title" ^value %selected/title ^^required))
   (label
     (input ^key %$"checked-${selected/id}" ^type "checkbox"
       ^field "safety_checked" ^checked %selected/safety_checked)
     "Safety review complete")
   (button ^type "submit" "Save job"))
```

The action receives `title` and `safety_checked` as named arguments together with `id` and `revision`. Text and number inputs produce strings; a checkbox field produces a Bool. Parse numbers in the action. Use the exact field names, underscores included.

Extra elements in a stateful view: `form`, `label`, `input`, `textarea`, `select`, `option`, `table`, `thead`, `tbody`, `tr`, `th`, `td`. Extra properties:

| Property | Meaning |
| --- | --- |
| `key` | Nonempty identity, unique in the view. Required on forms, fields, and `state`/`action` controls. Include the entity id when a different entity needs a different editor. |
| `field` | Named function argument collected from the enclosing form. Must sit inside one form and be unique in it. |
| `state` | A declared `view_state` field this control updates (inputs use their value, checkboxes a Bool, buttons their `value`). |
| `action` | A function from the row's `actions`, called by a form submission or a button. |
| `args`, `positional` | Static named arguments (map) and positional arguments (list). A button's `args` override the form's; field values override both. |
| `success_state` | A scalar `view_state` patch on an action form, applied after the action succeeds. |
| `dismiss` | `true` on the `state` button that closes a modal dialog; Escape presses it. |
| `value`, `checked`, `selected`, `required`, `placeholder`, `rows`, `for`, `name` | Ordinary control attributes. |

Input `type` is `text`, `search`, `checkbox`, `number` or `hidden`. A textarea's plain-text children become its initial `value`; an explicit `value` wins. `^record_chord true` on a text field with a `field` records a key chord such as `Ctrl+Shift+KeyK` instead of typing.

### Modal dialogs

A node with `^role "dialog"` and `^aria_modal "true"` is a modal dialog. View state opens and closes it: render it while a state field selects it, and omit it otherwise. Wrap it in a `web_dialog` backdrop and give it the `web_dialog_panel` class. While it is open, the browser focuses its first control, keeps Tab and Shift+Tab inside it, and presses its `dismiss` button on Escape. When it closes, focus returns to the control that opened it.

```gene
(quote
  (div ^key "edit/dialog" ^class_name "web_dialog"
    (form ^key "edit" ^class_name "web_dialog_panel" ^role "dialog" ^aria_modal "true"
      ^aria_label "Rename job" ^action "rename_job" ^success_state {^selected ""}
      (h3 "Rename job")
      (label "Title" (input ^key "title" ^field "title" ^^required))
      (div ^class_name "web_actions"
        (button ^key "edit/save" ^type "submit" ^class_name "web_primary" "Save")
        (button ^key "edit/cancel" ^type "button" ^class_name "web_secondary"
          ^state "selected" ^value "" ^^dismiss "Cancel")))))
```

A dialog owns the feedback for the action its form submits. While the action runs, the dialog is marked busy, its dismiss button and Escape wait, and no page notice appears. `success_state` clears the selection after the action succeeds, so the dialog closes with no notice. A failed action leaves the dialog open with the entered values and shows the error inside it, below its controls, until the next submission. Only an uncertain outcome, which needs Resolve, becomes a page notice.

> **Watch out:** the validator refuses ambiguous controls with these messages: `interactive controls and forms require stable keys`, `view keys must be nonempty and unique`, `draft fields must belong to a form`, `duplicate form field`, `nested forms are unsupported`, `a control cannot be both a draft and view state`, `unsupported interactive input type`. Fix the tree; the host never guesses.

Drafts, saves, revisions and receipts are in [UI](ui.md).

## Images

`(img ^src "assets/diagram.svg" ^alt "Diagram" ^width 1000 ^height 1000)` shows a workspace image. `src` is a workspace-relative path, not a URL: extension `.svg`, `.png`, `.jpg`, `.jpeg` or `.webp`, at most 240 bytes of letters, digits, `_`, `-`, `.` and `/`, no absolute, hidden, `.` or `..` segments. `alt` is required (`""` marks a decorative image), `width` and `height` are integers from 1 to 2048, and an `img` has no children. The tree carries `/api/v9/ui/image?path=...`, served behind the owner's authentication.

The server reads regular files of 1 byte to 1 MiB that resolve inside the workspace. SVG is accepted only as an inert subset (`svg`, `defs`, gradients, `g`, `rect`, `path`, `line`, `circle`, `ellipse`, `text`, local `url(#id)` paints); scripts, event handlers, CSS, entities, embedded images, animation and external references are refused. Any failure reads `Workspace image is unavailable or invalid.`

Host-owned classes overlay controls on an image:

```gene
(quote (div ^class_name "web_image_surface"
  (img ^src "assets/board.svg" ^alt "Board" ^width 1000 ^height 1000)
  (div ^class_name "web_image_grid" ^columns 9 ^inset 5
    (button ^key "point-a" ^class_name "web_image_point"
      ^action "choose" ^args {^point "0"} ^aria_label "Choose point A"
      (img ^src "assets/stone.svg" ^alt "Stone at A" ^width 100 ^height 100)))))
```

`web_image_surface` is responsive (960 px maximum width) and its direct image sets the aspect ratio. Only a `div` with class `web_image_grid` accepts `columns` (1–25) and `inset` (0–25, percent); its children fill equal cells row by row, so give complete rows. The overlay takes no style strings.

## Ship client code

A component cannot run code. When a view needs interactive browser behavior (an editor, a canvas), the plugin contributes a compiled Gene module through `browser_clients` and mounts it in an outlet:

```gene
(host .PluginHost:contribute "browser_clients"
  {^name "editor_view" ^title "Gene editor view" ^asset asset ^scope "view"})
(host .PluginHost:contribute "web_components"
  {^name "editor_view" ^title "Gene editor" ^slot "view"
   ^view_state {^path ""} ^state_version "1"
   ^render (fn [context]
     `(div ^data-outlet "editor_view" ^key "editor_view_outlet"))})
```

`asset` is prepared with `$web/load` when the plugin descriptor is built (in `init`), before `activate` runs; an optional `style` is prepared with `$web/stylesheet`. `scope` is `page` (the default, mounted into the page toolbar and composer) or `view` (mounted only in a view outlet). A client name is lowercase letters, digits and `_`. The host publishes the module under a content-addressed URL, so a contribution cannot name an arbitrary JavaScript URL.

An outlet is a `div` with `^data-outlet NAME` and a `key`, no children, and `NAME` must be an enabled `browser_clients` row. The host keeps the DOM node across view updates and disposes the mount when the outlet disappears, the view or workspace changes, or the contribution is replaced or disabled. The module reads `root/harness_bridge` (including `view` and `save_view_state`) and publishes `root/harness_controller`. [Web client](web_client.md) owns the bridge and controller protocol.

> **Watch out:** a missing asset fails with `A browser client needs a web_module or web/load asset.`; an outlet without a browser contribution fails the view render with `view outlet requires an enabled browser contribution editor_view`; an outlet with children fails with `data-outlet owns its children and must be empty`.

## Validate and preview

The row's shape and any static `view` are validated when the row is contributed, and a bad row fails the contribution. A `render` result is validated each time it renders, so a bad tree in a slot component is reported as that component's `error` and the component is not drawn. The safe UI and the recovery page draw no plugin components.

For a stateful view, `(ui_preview "project_board" {^filter "ready"})` renders it without a browser through the same renderer and validator, and returns the full tree or the validation error. A successful preview proves the tree for the supplied context; layout and interaction still need a browser. Publication feedback, receipts and `ui_configure` are in [UI](ui.md).
