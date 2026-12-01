# Channels (Slack)

This chapter connects a Harness workspace to a messaging channel so people can start and continue conversations from Slack, and describes the host seam a new channel transport implements. After it you can set up Slack, recover stuck deliveries, and write a transport plugin.

A Slack channel maps to one Gene workspace, and a Slack thread maps to one Harness session. The Harness **channel host** owns accounts, routes, queues and delivery receipts. A **transport plugin** (Slack is built in) owns the connection and contributes a `channel_transports` row.

## Slack concepts and their Harness meaning

| Slack | Harness |
| --- | --- |
| Installed app/bot in a team | an **account** |
| A channel the bot belongs to | a **route** to one Gene workspace |
| A thread (identified by its root message) | a **session** |
| A reply in that thread | another request in the session |

```text
account: work
  #gene-calculator → workspace calculator
    "Build a calculator" thread → session A
    "Investigate startup" thread → session B
```

A top-level message in a routed channel starts a session; replies in its thread continue it. A new top-level message is a new session. Sessions in one workspace still share files, plugins and memory. Routing uses IDs, never display names.

## Set up Slack

Create a Slack app with Socket Mode on and an app token (`connections:write`). Give the bot `chat:write`, `app_mentions:read`, `channels:read`, `channels:history` and `users:read` (add `groups:read` and `groups:history` for private channels), subscribe to `app_mention` and `message.channels` / `message.groups`, and invite the bot to the channel.

Put the tokens in a local credential file. One `name: value` or `name=value` per line; a line's name must contain `bot`+`token` (`xoxb-…`), `app`+`token` (`xapp-…`), `user`+`token` (`xoxp-…`, the operator's, required for pairing) or `channel`+`id` (the channel ID):

```text
bot_token: xoxb-…
app_token: xapp-…
user_token: xoxp-…
channel_id: C0123456789
```

Register an account, then a route. Both take a Gene data file; run the commands against the workspace that owns the connection:

```text
gene-harness --workspace OWNER channels account work --file account.gene
gene-harness --workspace OWNER channels route work --file route.gene
```

```gene
# account.gene
{^secret_file "~/.secrets/slack-work"
 ^library "/absolute/path/to/libgene_websocket.dylib"}

# route.gene
{^channel "C0123456789"
 ^workspace "/absolute/path/to/calculator"
 ^approved ["U0123456789"]
 ^require_mention true}
```

`library` is the native WebSocket adapter from [genex/websocket](../../../../src/genex/websocket/README.md). Add `^transport "slack"` to the account file only when several transport plugins are installed.

Pairing verifies the bot, operator and app tokens name one app in one team, the bot belongs to the channel, and Socket Mode answers with that app's hello. Route setup verifies the bot is a member of a non-DM channel. The workspace directory must already exist.

If the route's workspace is another host, start that host and bind it:

```text
gene-harness --workspace WORKSPACE channels bind ROUTE_ID --file binding.gene   # {^owner_root "/absolute/owner/dir"}
```

A route to the owner's own workspace binds itself.

> **Watch out:** one app has one connection owner. A second Socket Mode receiver on the same app is refused with `conflicting_receiver` ("Another Socket Mode receiver is connected to this Slack app."), because Slack delivers each event to any one open connection.

## Who may start work

Approving a Slack user lets them ask the agent to run Gene code with the Harness account's file and process access. Installing the app or joining the channel grants nothing.

- A route's `approved` list is the allowlist (default: only the paired operator). Editing it takes effect without re-pairing.
- The connection owner holds the one authoritative list. Workspaces ask it again before admitting every queued batch, so a user revoked while queued is dropped, and an unreachable authority holds the queue.
- Messages from users who are not approved are recorded as denied. They create no session, are not queued and never reach the model, in bound threads too.
- `require_mention` (default true) means a top-level message must mention the bot to start a session. Replies in an active thread never need a mention. With `^require_mention false`, an unmentioned top-level message is first judged by the `channel/addressed` quick decision, and one clearly meant for other people does not start work ([Decisions](decisions.md)).
- `^enabled false` pauses a route; one workspace may have only one enabled route.

Events from bots, edits, other subtypes and the bot's own messages are ignored.

## Threads, the queue and batching

The first message of a thread creates a session titled from it and binds `(account, team, channel, root timestamp)` to the session ID atomically, so repeated deliveries cannot create two. Slack timestamps stay strings. If the session is deleted, a reply in its thread gets "This Harness conversation was deleted. Start a new top-level request in a new thread."

Slack events are recorded durably before Slack is acknowledged, then handed to the workspace. A duplicate event, or the same message arriving as both `message` and `app_mention`, runs once; the same ID with different content is a `submission_conflict`. A reply that arrives before its root waits up to five minutes.

Messages that arrive while the session is busy wait in a durable queue, in arrival order. When the session can take work, the eligible waiting messages are combined into one request that keeps each message's author and Slack message ID:

```text
[Slack message 1700000000.000200 from U0123456789]
also add subtraction
```

Authorization is rechecked per part, and denied parts are dropped. A batch over 1024 messages or 64 KiB is held (hold `oversized`), never truncated.

Queued work is blocked by **temporary** holds (a round running, waiting for answers, an automatic continuation) that clear when their cause ends, and **operator** holds (`stop`, `failed`, `interrupted`, `manual_pause`, `oversized`, `uncertain_admission`, `deleted`) that stay until someone resumes. An unrelated browser round never clears an operator hold.

## Controls in a thread

An approved participant can write these as plain thread messages. Slash commands cannot be used inside threads.

| Message | Effect |
| --- | --- |
| `!status` | agent state, pending count, queue revision, held or enabled |
| `!stop [ROUND_ID]` | cancel the round and add a `stop` hold |
| `!continue [ROUND_ID]` | continue a paused round once |
| `!continue-until-finished [ROUND_ID]` | continue automatically; queue holds are kept |
| `!resume-queue REVISION` | clear operator holds; REVISION must match `!status` |
| `!replace-paused ROUND_ID REVISION` | abandon a paused round and run the queued messages instead |
| `!answer BATCH_ID {JSON}` | answer a question the agent asked |

A stale revision fails with "The queue changed; inspect its current state before resuming." `!resume-queue` never replaces an unresolved paused task and never clears work still running. A trailing "Sent using @app" attribution that Slack integrations add is stripped from commands only. Controls are idempotent per message; resending a control with different text is a `submission_conflict`.

From the host, `channels queue --session ID` shows holds, revision and pending messages, and `channels resume --session ID --revision N` clears operator holds.

## Replies and progress

The bot posts into the thread:

- a working-status message per round, edited as the round changes and **deleted** when the round finishes;
- each final reply as `Agent:` on its own line above the text, split into parts of at most 3000 bytes without breaking code fences or links;
- browser messages in a Slack-bound session as `User (Harness browser):`, and questions with the exact `!answer` line to send;
- queue-hold notices.

Code, console output and generated follow-up requests stay in the Harness transcript. Images show their alt text and a pointer to the Harness session.

`channels settings --file FILE` sets two values per workspace:

```gene
{^surface "mrkdwn"          # or "markdown" for Slack AI surfaces
 ^public_url "https://harness.example.com"}
```

`public_url` is the browser address Slack users can reach, with no credentials, query or fragment; the transcript pointer becomes `PUBLIC_URL/?session=ID`. Without one, or with a loopback address, replies say `Harness session ID` instead of a broken link. A bad value fails with "Use a reachable browser URL without credentials, query or fragment, or leave it unset."

## Delivery, retry and receipts

Every outgoing message is a durable delivery with a stable ID, written before any network call. The workspace hands it to the connection owner, which sends it part by part through the transport's `send`.

- A part is claimed (`sending`) before the call. Later parts never pass a part that is pending, uncertain or failed, so thread order holds.
- Posts are paced per channel (1100 ms for Slack). A `429` is honoured with its `Retry-After`, shared across the app/team, and survives restarts.
- An outcome is `sent`, `pending` (retry at `retry_at`), `failed` or **`uncertain`**: a timeout, `5xx` or lost response may or may not have posted. After a restart a `sending` part is also uncertain.
- Uncertain parts are never re-posted blindly. The host scans one bounded history page per pass for exactly one bot message tagged with the delivery, part, revision and body digest. A match marks the part sent; an empty page proves nothing.
- Pending progress edits for a newer revision replace the older one; an older revision never overwrites a newer one.

> **Why:** exactly-once posting is impossible across a lost response, so Harness keeps "known failure" and "unknown outcome" apart and asks the operator when it cannot tell.

Failed and uncertain deliveries show beside the browser composer with their delivery ID.

## Recover a stuck delivery or batch

```text
gene-harness --workspace OWNER channels status
gene-harness --workspace OWNER channels delivery DELIVERY_ID
gene-harness --workspace OWNER channels resolve-delivery DELIVERY_ID --file resolve.gene
```

```gene
{^revision 0 ^review_revision 0 ^part 0 ^decision "retry"
 ^reason "Checked the Slack thread; this part was not posted."}
```

Copy `revision` and `review_revision` (zero when absent) from `channels delivery`. `decision` is `sent` (with the real Slack `ts`), `retry` or `failed`. Only an `uncertain` or `failed` part can be resolved, and a stale review is refused ("Review the current delivery before resolving it.").

> **Watch out:** `retry` can duplicate a message if the first post actually succeeded. Check the thread first.

For an oversized batch, `channels queue --session ID` lists the pending parts with authors and message IDs. Drop some with `channels discard --session ID --revision N --file FILE` (`{^ids ["…"] ^reason "…"}`), then `channels resume`. Discarding keeps the hold.

For a batch whose admission cannot be confirmed (hold `uncertain_admission`, receipt expired), use `channels resolve-batch --session ID --revision N --file FILE` with `{^batch "BATCH_ID" ^decision "discard" ^reason "…"}`; `requeue` accepts a possible replay. Resume separately.

`channels status` shows accounts, routes, health and pending intake/output; it never shows credentials.

## Add a browser conversation to Slack

A browser-only conversation (not Slack-created, not a delegation child) shows **Add to Slack** when its workspace has a route, once the agent is idle. It posts the session title as a thread root and copies user prompts and final replies in order. Later browser and Slack messages share the session, and its title becomes a link to the thread. A deterministic delivery ID makes retries reuse the same root. A busy session is refused ("Wait for the Agent to finish before adding this conversation to Slack."), and a conversation cannot be deleted while its share is unresolved.

## The `channels/host` seam

A transport plugin requires `channels/host` and resolves a `ChannelHost`:

```gene
(let channels (host .PluginHost:resolve "channels/host"))
(channels .ChannelHost:accounts "slack")        # account records with config
(channels .ChannelHost:receive "work" event)    # durable ingress; ack the envelope after it returns
(channels .ChannelHost:report "work" true "connected")
channels/.ChannelHost:tick                       # one pass of host work
```

| Message | Purpose |
| --- | --- |
| `state []` | public owner state and health |
| `options []` | host options: test hooks, and `^start false` (leave the loop to the caller) |
| `accounts [transport]` | the transport's account records, sorted by ID, including opaque `config` |
| `receive [account event]` | record an event; returns the disposition |
| `report [id connected code]` | publish connection health |
| `tick []` | one pass: handoffs, admission, projection, delivery |

An event is `{^event_id ^content ^message ^mentioned ^raw}`. `content` is the dedup and conflict source. `message` (`{^channel ^thread ^message ^author ^text}`) is present only for eligible input, otherwise `^reason` says why it is ignored. The transport authenticates and normalizes; the host bounds and orders identifiers.

The transport contributes a `channel_transports` row named like its accounts' `transport`:

| Field | Called with | Returns |
| --- | --- | --- |
| `state []` | | public connection state |
| `render` | `{^kind ^text ^session ^reference ^settings}` | `[{^text ^blocks?}]`; kind `title` renders a thread root |
| `send` | `{^account ^intent ^delivery ^revision ^index ^part ^ts ^thread}` | `{^status sent\|pending\|uncertain\|failed ^ts ^error ^retry_at}` |
| `remove` | `{^account ^intent ^delivery ^part}` | outcome; without it a progress message stays |
| `reconcile` | `{^account ^delivery ^new_root}` | `{^matches [{^index ^ts}] ^cursor}` |
| `lookup` | `{^kind user\|channel\|thread ^account ^data}` | `{^name}` or `{^url}` |
| `verify_account` | `{^data}` | `{^identity ^config ^channel?}` |
| `verify_route` | `{^account ^channel}` | fails unless the bot may post there |
| `settings` | `{^data}` | the transport's workspace settings |
| `pace_ms` | | minimum gap between posts per channel (default 1100) |

`ts` on `send` updates an earlier post; `thread` replies in a thread (nil starts a root). A callback that raises is surfaced as a `ChannelError` with its `code` and `retry_after_ms`; an unclassified `send` failure leaves the part `uncertain` and an unclassified `remove` leaves it `pending`. A transport that has no row field gets `unsupported`. Raise typed errors, and never put credentials in messages.

The host registers the channel initiator `<transport>/channel` (prefix `channel:<transport>/`) for each configured transport, so queued work stays admissible while its plugin is off. Slack runs its Socket Mode receiver as a slot service `channels/slack`; a successor that takes the slot disconnects it first. It pings every 30 s, reconnects after 90 s without a frame, and backs off from 1 s to 30 s.

## Retention

Terminal ingress, message, batch and delivery records keep seven days of deduplication evidence. Pending input and unresolved effects never expire. Delivered progress messages keep their message ID after the body expires, so later updates still edit the same message. Transcript history stays in the event store.
