# Notifications

This chapter covers publishing operator-facing notifications: how a plugin posts a message, updates or clears it, attaches actions, and reports a failed post without disturbing the work that triggered it. It also describes what the operator sees in the Notifications center.

After it you can publish a keyed milestone from a plugin, read back its receipt, and decide what belongs in a notification and what does not.

A notification is a short, retained message from a source (a plugin or the operator) to the single operator. It points at evidence the work already saved; it is not a question, a transcript, or a progress log. Messages never enter model history by themselves.

## Publish from a plugin

A plugin publishes through the `PluginHost` it received in `^activate`, with `notify`:

```gene
(let receipt
  (host .PluginHost:notify
    {^key "edition-review" ^severity "success"
     ^title "Edition review finished"
     ^summary "Two stories still need copy review."
     ^origin {^entity "edition-42" ^revision "8"}
     ^actions [{^id "review" ^label "Draft a review"
                ^prompt "Review edition-42 at revision 8; explain blockers."}]}))
# {^ok true ^id "n-..." ^revision 1 ^sequence 1}
```

`notify` never raises for a bad message. It returns `{^ok true ^id ^revision ^sequence}` or `{^ok false ^code ^message}`, so inspect `ok`. The host stamps the source (the plugin id), the message id, timestamps, and the current session as `origin/session` when the call runs inside a conversation.

> **Why:** a failed notification must not abort the work that was being announced; the receipt lets the caller report the two outcomes separately ([Report a failure separately](notifications.md#report-a-failure-separately)).

| Code | Meaning |
| --- | --- |
| `invalid_request` | A field is missing, too long, of the wrong shape, or host-owned |
| `too_large` | The origin, an action, or the whole publication exceeds its limit |
| `not_found` | An action names a command, function, or component that is not registered |
| `forbidden` | A render callback tried to publish, or the source does not own the message |
| `unavailable` | The inbox is closed |
| `notification_failed` | Any other error, with its message |

## Message fields

The producer supplies declarative data; the host owns the rest.

| Field | Meaning | Limit / default |
| --- | --- | --- |
| `title` | Required headline | nonempty, 256 UTF-8 bytes |
| `summary` | Compact text | 4096 bytes; may be empty |
| `key` | Source-local key for updating one logical message | 128 bytes; `""` for none |
| `severity` | `info`, `success`, `warning`, `error` | `info` |
| `scope` | `workspace` or `session` | `session` when an origin session exists, else `workspace` |
| `origin` | Evidence references: `session`, `round`, `command`, `component`, `entity`, `revision` (text) | 4096 bytes as JSON; each value 1024 bytes |
| `detail` | Read-only quoted component tree ([Details](notifications.md#details)) | within the 32 KiB total |
| `actions` | Up to eight declared buttons ([Actions](notifications.md#actions)) | 32 KiB each |
| `expires_at` | Future epoch milliseconds | 30 days after a meaningful publication |
| `renew` | `^^renew` publishes a repeated occurrence | false |

The whole publication, including detail and actions, must fit in 32 KiB. A session-scoped message needs an origin session, so a message posted outside any conversation with `^scope "session"` fails with `Session messages need an originating session.`

Stored records add `id`, `revision`, `sequence`, `source`, `created_at`, `updated_at`, and `cleared_revision`. Do not supply `id`, `source`, `sequence`, `revision`, `state`, `kind`, `dismissible`, `response`, or `cleared_revision`:

```text
Notification kind is host-owned or unsupported.
```

> **Watch out:** a message that looks like a question does not create an answerable workflow. Questions stay owned by their conversation ([Operator input](operator_input.md)); publish a message that references the saved evidence.

## Keys, update, and clear

A non-empty `key` names one logical message of one source. Posting the same key again updates that message in place and raises its `revision` when anything changed; two sources may use the same key independently. A post without a key is always a new message.

```gene
(host .PluginHost:notification_update "n-..." {^summary "One blocker remains."})
# {^ok true ^id "n-..." ^revision 2 ^sequence 1}
host/.PluginHost:notifications     # this source's visible messages
(host .PluginHost:notification_clear "n-..." 2)
# {^ok true}
```

- `notification_update id changes` merges `changes` into the stored message and re-validates it. It needs a keyed message, cannot change the key, and keeps the original origin and the frozen action handles unless `changes` supplies `origin` or `actions`. It returns the same receipt as `notify`, so inspect `ok`.
- `notifications` lists this source's messages that are not cleared or expired. A plugin never sees another source's messages.
- `notification_clear id revision` clears the observed revision. It raises (a `NotificationError` carrying `code`) instead of returning a failure: `forbidden` (`Publisher does not own this notification.`), `not_found` (`Notification is no longer retained.`), or `invalid_request` (`Invalid observed message revision.`) when `revision` is below 1 or above the message's revision.

Clearing a revision hides that revision only. A later meaningful publication of the same key shows the message again; an old snapshot cannot restore a cleared revision.

> **Watch out:** `notification_update` on an unkeyed message returns `{^ok false ^code "invalid_request" ^message "Updates require a keyed publication."}`. Give every message you intend to update a key.

## Meaningful change and renewal

A repeated post of the same key is meaningful, and shows as new, only when `title`, `summary`, `severity`, `actions`, `origin`, or `scope` changes, or `^^renew` is set. A meaningful publication gets a new `sequence`, restarts its 30-day expiry, and counts as unread again.

A post whose meaningful fields are unchanged keeps the message's unread state and any cleared state. If its `detail` and `expires_at` are also unchanged, it is a no-op and returns `{^ok true ^id ^revision ^sequence ^unchanged}` with the old numbers.

```gene
(host .PluginHost:notify {^key "review" ^title "Review ready" ^summary "Two blockers."})
(host .PluginHost:notify {^key "review" ^title "Review ready" ^summary "Two blockers."})
# second call: {^ok true ... ^unchanged true}
(host .PluginHost:notify {^key "review" ^title "Review ready" ^summary "One blocker."})
# meaningful: new sequence, shown as new again
```

`expires_at` accepts only a future epoch-millisecond `Int`; anything else fails with `expires_at must be a future epoch millisecond value.` The inbox keeps at most 256 messages (the oldest are dropped first) and drops expired ones.

> **Why:** a plugin can republish its latest state on every check without re-alerting the operator. Only a change worth reading raises attention.

## Progress

`^^progress` publishes a transient progress line instead of a stored message:

```gene
(host .PluginHost:notify {^key "review-progress" ^^progress ^summary "Checking saved stories"})
# {^ok true ^transient true}   or   {^ok true ^coalesced true}
```

Progress needs a stable `key` and a `summary` of at most 2048 bytes. The host delivers it live to connected clients, coalesces calls for the same source and key within 100 ms (`coalesced`), writes no checkpoint, and does not replay it after a reconnect. Use progress only when no existing job or receipt already exposes the state; persist a message at meaningful milestones, not at every percentage.

## Actions

Each action is a button the operator must click; arrival never changes the selected panel or conversation. An action declares an `id` (up to 80 bytes, unique in the message), a `label` (up to 120 bytes), and exactly one behavior:

| Behavior | Effect when clicked |
| --- | --- |
| `^reference {...}` | Opens original work: `session`, `round`, `command`, `artifact`, `entity`, `component`, and a scalar `view_state` patch |
| `^prompt "text"` | Drafts text into the composer, prefixed with the notification id, revision, source, and origin; the operator decides whether to send it |
| `^function "name" ^args [...] ^named {...}` | Runs a registered function as an ordinary budgeted command with a receipt |
| `^command "/name args"` | Submits a registered operator command through normal admission |

```gene
{^id "open" ^label "Open the run"
 ^reference {^session "s-1" ^round "round-3" ^artifact "reports/review.md"}}
```

A reference needs an origin `session`, except a workspace-view reference, which needs a `component` and no `round`, `command`, or `artifact`. `artifact` is a workspace-relative path shown through the bounded `/view` reader. `view_state` values must be scalars (`Str Bool Int Float Nil`). A `prompt` and a `command` are bounded to 16384 bytes; a `command` must start with `/`.

Function, command, component, and publisher revisions are frozen when you publish. If the plugin is replaced or disabled, or the function or command is replaced, clicking the old action is refused with `revision_conflict` rather than rebinding to new code; re-publish after reviewing the original work. A reference stays useful as evidence. Running actions use ordinary request ids and digests, so a retry of an unknown outcome reuses the original identity; a retry that changes its payload fails with `Action retry changed its original payload.`

> **Watch out:** an action with none or several behaviors fails with `An action requires exactly one behavior.` A function or command that is not registered at publish time fails with `Notification function is unavailable.` or `Notification command is unavailable.`

## Details

`detail` is an optional read-only quoted component tree for the center: text, lists, tables, links, and progress from the bounded component vocabulary ([Web components](web_components.md)).

```gene
^detail `(section (p "See the saved review before publishing.") (ul (li "Story 3") (li "Story 7")))
```

Details cannot hold `form`, `input`, `textarea`, `select`, `option`, or `button` nodes, nor props such as `action`, `command`, `prompt`, `state`, or `field`:

```text
Notification details are read-only; declare actions separately.
Notification details cannot contain callbacks or hidden actions.
```

Declare buttons in `actions`. Rich detail is omitted by the recovery UI (`/ui/default`); the title, summary, and host controls stay usable. Changing only `detail` of an existing message neither renews it nor resurfaces a cleared revision.

## Report a failure separately

A plugin that saves something and then announces it has two outcomes. Return both, and never turn a committed save into a failed save because the announcement failed.

```gene
(fn save_and_announce [host, edition]
  (let receipt (save_edition host edition))   # the business save; raises on failure
  (let note
    (host .PluginHost:notify
      {^key $"edition-${edition/id}" ^severity "success"
       ^title "Edition saved" ^summary $"Revision ${edition/revision} is saved."
       ^origin {^entity edition/id ^revision ($to_str edition/revision)}}))
  (if (== note/ok true)
    {^receipt receipt}
  else
    {^receipt receipt
     ^warning $"Saved, but the notification failed: ${note/message} (${note/code})"}))
```

Post after the save has committed, from facts the save returned. Announce only meaningful, saved milestones: not a percentage, an unsaved draft, or a duplicate of a pending question. Keep your policy (when to notify, what the summary says) in your plugin's own usage chapter and register short function descriptions and tags; do not paste a manual into the initial prompt ([Discovery](discovery.md)).

> **Watch out:** a render callback cannot publish or change messages. Calling `notify` there returns `{^ok false ^code "forbidden" ^message "Render callbacks cannot publish or change notifications."}`.

## What the operator sees

The Notifications center in the web client combines three sources, each owned by a different authority:

| Source | Owner | Lifetime |
| --- | --- | --- |
| Local feedback | The browser interaction (a copy, an action in progress) | Keyed notice; errors and unknown outcomes keep their recovery controls |
| Workflow projection | The original question, receipt, pending submission, or session attention | As long as its workflow says so |
| Producer message | The publishing source, in the inbox | Retained, with revision-checked clear |

Questions and attention are projections of their conversation, not stored notifications. A conversation that needs a response appears under Needs attention; the operator can answer in place or open the conversation, and background answers use the same editor state as the conversation ([Operator input](operator_input.md)). A pending question has no generic clear or timeout: Answer, Skip, Dismiss all, or cancel decides its lifetime.

Opening or closing the center keeps the selected conversation, the composer draft, and question drafts. The button shows the count of workflows needing attention and of new messages, for example `Notifications · 2 · 1 new message`.

Workspace actions that succeed are quiet. An action still pending after 500 ms shows one keyed `Working…` notice, which a late timer cannot revive after completion.

## The inbox and acknowledgment

Producer messages live in an independent checkpointed store at `.gene-harness/notifications` in the workspace. Publishing, acknowledging, and clearing do not write plugin state or the model transcript, and do not invalidate unrelated workspace views. A headless plugin can publish with no browser open; the operator sees the retained messages on the next open.

A message is new when its `sequence` is above the opened watermark. Opening the center, the `Mark messages opened` button, or `gene-harness notifications ack` advances the watermark to the observed snapshot, so a message published after the snapshot stays new. `Clear messages` clears the observed revision of each message and never answers a question, cancels a task, or acknowledges session attention.

```text
gene-harness notifications list
gene-harness notifications show ID
gene-harness notifications clear ID --revision N
gene-harness notifications clear --all
gene-harness notifications ack
gene-harness notifications watch
```

The CLI uses the same inbox through the attached connection. The same operations are available over HTTP under `/api/<version>/notifications` (`GET` list, `GET .../ID`, `POST` publish, `POST .../ack`, `POST .../clear`, `POST .../action`).

## Operator-owned messages

The `notifications` built-in plugin gives the model and the operator five functions that publish and manage messages under the source `operator`. A plugin may replace it; it uses the `notifications/host` service (`NotificationHost`, with `post`, `update`, `list`, `detail`, `clear`), which also reads the whole inbox.

```gene
(notification_post {^key "edition-review" ^severity "warning"
                    ^title "Two stories need copy review"
                    ^summary "The edition review finished; two saved stories have blockers."})
(notification_list)               # {^revision ^watermark ^opened ^new_messages ^messages [...]}
(notification_detail "n-...")
(notification_update "n-..." {^summary "One blocker remains."})
(notification_clear "n-..." 1)
```

`notification_post` and `notification_update` return the same receipt as `PluginHost:notify`. Use these for the operator's own notes; a plugin publishes with its `PluginHost` so the message carries the plugin as its source and can only be updated or cleared by it.
