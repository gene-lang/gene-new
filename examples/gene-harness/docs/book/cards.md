# Cards

Cards are inline conversation widgets that response code places in its own session: static cards with buttons, question views, and live cards that keep state and redraw without a model call per click. After this chapter you can show a card, make it interactive, give a question a custom view, and know what the host checks and refuses.

A card is a value stored with the session, not an installed extension. It appears in the transcript at the turn that made it and stays there. Cards need no plugin and are not managed by the plugin manager. A card tree uses the vocabulary of [Web components](web_components.md) plus a few card-only attributes.

## Show a static card

```gene
(card "plan" ^title "Migration plan"
  `(section
     (p "Three steps, about 40 files.")
     (button ^prompt "Start step 1." "Start step 1")))
(Outcome ^^done ^reply "The plan is in the card above.")
```

- `^title` is required: one line, at most 60 characters. The host draws it outside the tree, so do not repeat it inside.
- The id matches `[a-z0-9][a-z0-9_]{0,39}`. Calling `card` again with the same id redefines the card where it is; a later turn then shows a short `Updated: <title>` line linking to it.
- `^prompt "text"` on a button fills the composer. `^command "/cmd ..."` runs a slash command in this session as if the user typed it.
- The tree is a quasiquoted node (`` ` ``) or data tree. Splice computed children with `%value` and `%list...`.

> **Why:** a card with command buttons carries stored code (a `/run` or `/sh` line). After a page reload it is disabled until the user clicks **Enable** ([What the user sees](cards.md#what-the-user-sees)).

> **Watch out:** `card` takes a literal call in response code. Calling `card` any other way than as a direct call fails with `call card directly as (card "id" ^title "..." ...) so its functions are kept as source`.

## Attach a card to the final reply

Use `^reply_cards` on a final `Outcome` to show existing cards below the reply text, outside the collapsed turn details.

```gene
(Outcome ^^done ^reply "Here is the intraday chart." ^reply_cards ["nvda_intraday"])
```

Use the actual IDs from this conversation, in the order you want the cards shown. The list accepts up to four distinct IDs. You can reference a card defined earlier, even if its original turn is on an older history page. The reply shows the card's current state with the usual action and Enable rules. The original card keeps its place in the transcript. Keep `^reply` nonempty.

## Live cards

A live card keeps `^state` plus `^view` and `^update` functions, so the user can toggle and edit without a model call per click, then send the result once.

```gene
(card "renames" ^title "Proposed renames"
  ^state {^items [{^from "fetch_all" ^to "load_all" ^keep true}
                  {^from "do_it" ^to "apply_patch" ^keep true}]}
  ^view (fn [state]
    (let rows [])
    (for item in state/items
      (let label (if item/keep "Keep" else "Skip"))
      (rows .push `(li ^key %item/from
        (button ^key %$"toggle-${item/from}" ^update "toggle"
          ^args %{^from item/from} %label)
        (code %$"${item/from} -> ${item/to}"))))
    `(section (ul %rows...)
       (button ^key "send" ^send "Apply the renames I kept." "Send to Gene")))
  ^update (fn [state action]
    (if (== action/name "toggle")
      {^items (state/items .map (fn [item]
        (if (== item/from action/args/from)
          {^from item/from ^to item/to ^keep (! item/keep)}
          else item)))}
      else state)))
(Outcome ^^done ^reply "Toggle the renames you want, then send them.")
```

| Part | Rule |
| --- | --- |
| `^state` | Data that serializes; at most 64 KiB. Defaults to `{}`. |
| `^view` | `(fn [state])` returning a tree. Runs on every redraw under a 1 s / 32 MiB budget; durable Harness writes fail inside it, so it must not have side effects. |
| `^update` | Optional `(fn [state action])` returning the new state, under a 2 s / 64 MiB budget. `update` should only compute; put effects in a command button or hand them to the model with `^send`. |
| `action` | `name` (the control's `^update` value), `args` (its `^args`) and `fields` (a form's field values). |

Live controls are buttons or forms with `^update`, buttons with `^send`, and `^prompt` and `^command` buttons. A control carries exactly one action (`a card control needs exactly one action`).

> **Why:** `^view` and `^update` are kept as source and evaluated fresh on every call, so a card keeps working after the turn that made it ends and after a restart.

> **Watch out:** `^view` and `^update` must be literal `(fn ...)` forms in the `card` call, each at most 16 KiB of source. Anything else fails with `card ^view must be a literal (fn ...) form`. A turn's local variables are not visible inside them: put the data a card needs in `^state`.

## Forms and keyed controls

A live card may contain forms whose submission calls `update`:

```gene
`(form ^key "rename" ^update "rename"
   (label "New name" (input ^key "name" ^field "name" ^value %state/name))
   (button ^key "go" ^type "submit" "Rename"))
```

The `update` function receives the field values as `action/fields` (`{^name "..."}`). Rules the host checks:

- Every control with an action, every form and every field needs a unique, nonempty `^key`: `card controls and forms require stable keys`, `card keys must be nonempty and unique`.
- A field (`input`, `textarea`, `select` with `^field`) belongs to exactly one enclosing form, and field names are unique in it: `card fields must belong to a form`, `duplicate form field`.
- A card form needs `^update` and cannot nest: `a card form needs an update action`, `nested forms are unsupported`.
- Input `^type` is `text`, `search`, `checkbox`, `number` or `hidden`.
- `^update` needs a button or form; `^send` needs a button. Their text is nonempty and at most 4 KiB.

Static cards allow prompt and command buttons only: `update requires a live card with view and update functions` is the error for `^update` or `^send` on a static card.

## Define, update and read cards from a response

| Call | Effect |
| --- | --- |
| `(card "id" ^title "…" tree)` | Define or redefine a static card |
| `(card "id" ^title "…" ^state s ^view (fn …) ^update (fn …))` | Define or redefine a live card |
| `(card_update "id" state)` | Replace a live card's state |
| `(card_state "id")` | Read the title, kind, state and revisions of a card |

`card` returns a map with `id`, `title`, `kind`, `definition_revision`, `revision`, an `outline` of the drawn tree, and `warnings`. `warnings` names free names in `^view` or `^update` that the card's environment cannot resolve (a typo, or a turn variable); they also appear as a `card` item in the next request. The check never refuses a card.

Everything else is checked before anything is stored: id, title, state size, one `view` run, and the tree. A failed call raises an `OutcomeError` (`card plan: ...`), a new card is not created, and a redefined card keeps its previous version. Redefining a card replaces its whole definition, state included.

`card_update` on a card created in this round shows progress live and stores it when the turn ends. On a card from an earlier round it stores the state, runs no code, and marks the card out of date until the user redraws it. `card_update` on a static card fails with `card <id> is static; define it again to change it`; an unknown id fails with `no card <id> in this session`.

The card code sees the standard library, the workspace's plugin functions, `workspace`, `manager`, `session`, and `context` (a map with `session_id`, `session` and the session's current `round`, or nil). Nothing else.

## Show a card from a plugin

A plugin function that runs inside a turn places a card with `show_card`. It takes the arguments of `card`, but `^view` and `^update` are already quoted source:

```gene
(import show_card ^from "src/public/response.gene")
(show_card "board" ^title "Board" ^state {^n 1}
  ^view (quote (fn [state] `(p %($to_str state/n)))))
```

Outside an open turn in a conversation it raises `TurnClosed` (`show_card requires an open turn in a conversation`). A `^view` or `^update` that is not a `fn` form raises `card ^view must be a literal (fn ...) form`. [Plugins](plugins.md) covers plugin imports.

> **Why:** response code is rewritten so `card` quotes its functions. A plugin function is not rewritten, so it passes source itself.

## Give a question a view

A question may carry a `^view`. Buttons with `^answer` select that value in the question's draft (with `^^multi` they toggle it); the user still submits the batch with **Answer**.

```gene
(let tiles [])
(for id in ["c1" "c2" "c3" "c4"]
  (tiles .push `(button ^key %id ^answer %id
    (img ^src %$"out/${id}.png" ^alt %$"Candidate ${id}"))))
(Outcome ^questions
  [{^id "pick" ^prompt "Which candidate should I refine?"
    ^choices ["c1" "c2" "c3" "c4"]
    ^view `(div ^class_name "web_grid" %tiles...)}]
  ^reply "Pick the candidate to refine.")
```

- Every `^answer` value must be one of the question's `choices`, or text for a free-text question; it must be a button, with a text, number or boolean value. `question pick view answers x, which is not a choice` is the error otherwise.
- Question views take `^answer` and `^prompt` buttons, not `^command` (`question views cannot run commands; use a prompt button`), forms, `^update` or `^send`.
- After the batch is answered, dismissed or cancelled it is final: the transcript keeps the view with the saved answers marked and every control disabled, and reloading never reopens it.
- `^^submit_on_answer` makes a click submit at once. It is allowed only for a batch of one single-choice question with a view: `question pick submit_on_answer needs a single single-choice question with a view`. The default is select, then **Answer**, because a submitted answer is final.

Questions in general are in [Writing a response](responses.md).

## Question kinds that draw their own view

A plugin's `interactions` row may add `^render`, a function from the validated question to a view tree. A question of that kind without its own `^view` gets the rendered one, validated like any question view:

```gene
(host .PluginHost:contribute "interactions"
  {^name "image_choice"
   ^validate_request (fn [question] question)
   ^validate_reply (fn [value] value)
   ^render (fn [question]
     (let tiles [])
     (for path in question/images
       (tiles .push `(button ^key %path ^answer %path (img ^src %path ^alt %path))))
     `(div ^class_name "web_grid" %tiles...))})
```

The model then asks with data only:

```gene
{^id "pick" ^kind "image_choice" ^prompt "Which one?"
 ^choices ["a.png" "b.png"] ^images ["a.png" "b.png"]}
```

The render runs like a card view: leased, read-only, and within 1 s / 32 MiB, whatever budget the asking response had left. A render failure is `question pick image_choice render: <message>`. Registries are in [Registries](registries.md).

## What a card tree may contain

A card tree is validated with the web-component rules, then the card rules:

- Elements and attributes: the plain vocabulary of [Web components](web_components.md) (text elements, lists, `details`, `pre`, `code`, `progress`, `a`, `img` with a workspace path), plus the keyed controls above. Links need a local path, a fragment or an HTTPS URL.
- Not allowed: `switch_view` and `presentation` (`unsupported card attribute switch_view`), host widgets, scripts, and any other attribute outside the vocabulary.
- At most 24 levels deep and 64 KiB serialized (`card view exceeds 64 KiB (N bytes)`).
- Card-only attributes by mode:

| Attribute | Static | Live | Question |
| --- | --- | --- | --- |
| `^prompt`, `^command` | yes | yes | prompt only |
| `^update`, `^send`, forms, fields | no | yes | no |
| `^answer` | no | no | yes |

Validation errors from card trees end with `; read (doc "harness/cards") for the card contract`.

## What the user sees

- **Enable after a reload.** A card is enabled in the pages that are open when it is defined. Reloading disables every live card and every card with command buttons: each shows its last stored tree and an **Enable** button, which redraws the card with its stored code under the current workspace. Enabling a static card runs nothing.
- **The owning round.** While the round that defined a card runs, the card shows `Updating…` and refuses clicks. Clicks work again when the round ends or waits for answers.
- **A failed click leaves the card unchanged.** State and tree are committed together only when `update`, the state check, `view` and tree validation all succeed; otherwise the error shows on the card. Effects of anything `update` called are not undone.
- **Stale clicks are refused.** Every click carries the card's definition and card revisions. If another tab or the model changed the card, the host refuses the click and the card shows its current tree (`This card changed. It now shows its current state.`).
- **Send delivers what the user saw.** `^send` submits a chat message with a `[card.<id>] <title>` item holding the card's state. A changed card is refused, not sent with newer data.

Clicks that only call `update` never reach the model. A card reaches the model through `^answer`, `^send`, a `^prompt` the user sends, or `card_state` in a later turn. The terminal `transcript` prints a card as its title and text with buttons shown as `[label]`; cards are interactive only in the browser.

## Limits

| Limit | Value |
| --- | --- |
| Cards per session | 32 (`a session holds at most 32 cards`) |
| Title | 1 line, 60 characters |
| Id | `[a-z0-9][a-z0-9_]{0,39}` |
| State | 64 KiB of serializable data |
| `^view` or `^update` source | 16 KiB each |
| Tree | 24 levels, 64 KiB |
| `view` / `update` budget | 1 s, 32 MiB / 2 s, 64 MiB |
| Click arguments | 64 KiB |
| Retained click receipts | newest 256 per session |

## Click protocol

A page sends a click as `POST /api/v9/sessions/<session>/cards/<id>/actions` with `input_id`, `action` (`update` or `enable`), `name`, `args`, `fields`, `definition_revision`, `revision` and `generation` (the card's `action_generation`). The reply is a receipt with status `done`, `refused`, `failed` or `interrupted`, and the card's current public record. `GET /api/v9/sessions/<session>/card-actions/<input_id>` reads a retained receipt.

- A click is admitted durably before any card code runs, and a retained receipt answers a retry before any revision check; the same `input_id` with different content is refused as `submission_conflict`. A click admitted before a host crash resolves to `done` or `interrupted`, never to a second run.
- Click identities expire by generation (it advances every 128 admissions). A request older than the retained receipts, without a receipt, is refused with `receipt_expired`, never run again; the refusal carries the card's current `action_generation`.
- A click on a card the running round owns fails with `busy`.
- A command button registers with the round-resume barrier until the command ends, so answering the card's round waits for it.
- Round and command submissions accept `card` with `id`, `definition_revision` and `revision`. Commands from a static card check the definition revision; a live card's commands and every send check both, and the command or send text must still be on the card's current tree.
- The page receives a `card` push message with the card and an `event`: `defined`, `updated`, `enabled`, `stale` or `progress`.

Each card is stored as a `card/state` record in its session stream, keyed `card/<id>`, with its definition source, state, last tree, owning round, placement and revisions.
