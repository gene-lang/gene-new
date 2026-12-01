# Getting started

This chapter starts a Harness host on a project directory, opens its browser client, and drives it from the command line. After it you can run a workspace, pick a model provider, script a conversation without a browser, and recover a workspace whose plugins will not start.

One host owns one workspace directory. The `gene-harness` launcher starts that host (`web`), or a manager host that runs many workspaces (`manager`, see [the manager](manager.md)). Browsers and CLI processes are clients of the running host; they can come and go while rounds keep running.

## Start a workspace

Run the launcher with the project as the workspace and open the printed Browser URL:

```text
examples/gene-harness/bin/gene-harness web --workspace /path/to/project
```

With no command the launcher starts `web`. The launcher is a shell stub that runs a restart supervisor written in Gene, so Gene must be on `PATH` (or set `GENE_BINARY`). From the Gene repository the same host starts with:

```text
bin/gene run --package-root examples/gene-harness harness web --workspace /path/to/project
```

The workspace is chosen by `--workspace DIR`, then a non-empty `GENE_HARNESS_WORKSPACE`, then the launch directory; a relative path resolves from the launch directory. This holds for the host, the CLI clients and the offline maintenance commands, so one `export GENE_HARNESS_WORKSPACE=/path/to/project` lets every later command omit the flag.

When standard output is a terminal, startup prints a ready-to-open, authenticated Browser URL. Redirected output omits the token; print the URL again from another terminal with `gene-harness link`.

> **Why:** the token is the credential for the whole workspace, so it is printed only where a person is watching.

## The host and its workspace

The host changes into the workspace directory and keeps its state in `.gene-harness/`, which carries its own `.gitignore`. It holds a kernel lock on the workspace, runs the scheduler for triggers, and keeps sessions alive whether or not a client is connected.

- A second host on the same workspace fails and names the owner's PID and entry point. The kernel releases the lock after a crash, so starting again recovers the durable state.
- Every authenticated client has the same full workspace permissions. A new client does not invalidate the others.
- The `web` profile hosts an ordinary workspace; the `manager` profile adds the workspace manager plugin.
- `gene-harness stop` and `restart` control the host. When other sessions are active they require `--confirm`. The supervisor restarts the host when it exits with status 75, which is what `restart` does.

The first start picks a free loopback port and later starts reuse it. If that port is taken, a fresh start announces the new address. `--port PORT` selects a fixed port and fails when it is unavailable; a supervised restart also requires its original port.

> **Watch out:** the supervisor is for a foreground terminal. For unattended or background operation, use an external process supervisor; host diagnostics go to standard output and standard error.

## Native requirements

The packaged host declares native resources. ChatGPT sign-in verifies ID tokens with `genex/crypto`, which needs OpenSSL 3 and `pkg-config` when it builds. On macOS the build picks a compatible installed SDK when the default one cannot link; an explicit `SDKROOT` wins.

If package or native setup fails before the Harness `main` is entered, the launcher retries with the normal captured-source host. CLI and HTTP providers keep working in that case, and ChatGPT sign-in reports its own connection failure. Offline and recovery starts use the captured-source entry directly.

## Choose a provider

A new workspace has no model until you choose one. Open the Models page in the browser, or pass flags when you start the host:

```text
gene-harness web --workspace DIR --provider claude --model sonnet --effort high
gene-harness web --workspace DIR --offline
gene-harness web --workspace DIR --script replies.gene
```

`--offline` runs a model-free provider and `--script FILE` replays a fixed list of responses; both are for trying the Harness without credentials. The providers, their credentials, and the order in which provider, model and effort are chosen are in [Providers](providers.md).

## The command line

Every command is `gene-harness [--workspace DIR] [--json] COMMAND`. Commands that act on a conversation need `--session ID`; create one with `sessions create`.

| Command | Effect |
| --- | --- |
| `status`, `link` | Inspect the running host, or print its reusable owner URL. |
| `sessions [create --title T]` | List sessions, or create one and print its id. |
| `send [--wait] [--model ID] [--effort L] TEXT` | Submit a literal prompt; `--wait` waits for the result. |
| `run CODE`, `sh COMMAND`, `view PATH` | Run an operator command in the session and wait (`--no-wait` returns the admission). |
| `command /NAME ARGS` | Run any registered operator command. |
| `transcript [--before SEQ \| --after SEQ]` | Read a page of the session transcript. |
| `receipt ID`, `wait ID` | Inspect or wait for a round (`--command ID` for a command). |
| `receipt --request-id ID --kind round\|command` | Find a retained submission by the client's request id. |
| `answer --batch ID --answers JSON`, `dismiss --batch ID` | Answer or dismiss a question batch. |
| `cancel --round ID`, `cancel --command ID` | Cancel work explicitly. |
| `stop`, `restart` | Control the host. |
| `auth reset` | Replace the owner token, revoke client cookies, close authenticated streams. |
| `logs [--type T] [--level L] [--session ID] [--since MS] [--lines N] [--follow]` | Read host logs ([Logging](logging.md)). |
| `triggers [list \| create FILE \| update ID FILE \| delete ID \| occurrences [ID]]` | Manage triggers ([Triggers](triggers.md)). |
| `notifications [list \| show ID \| clear ID --revision N \| clear --all \| ack \| watch]` | Read and clear producer messages ([Notifications](notifications.md)). |
| `channels …` | Inspect and route channel transports ([Channels](channels.md)). |
| `plugins [--q TEXT] [--status STATE]`, `history [ID]`, `revert ID --revision N` | Inspect plugins and their composition history ([Plugins](plugins.md)). |

`--file FILE` reads prompt or code text from a file in the launch directory (the submitted code still runs in the host workspace). `--timeout-ms N` bounds local waiting. `--request-id ID --sequence N` retries the same retained submission.

> **Watch out:** the CLI never retries a mutation on its own. After an uncertain response, look the submission up with `receipt --request-id`; resubmitting needs the original request id, sequence and identical text, and returns the stored receipt instead of running again.

## Exit statuses and waiting

Closing or interrupting a client stops observation; admitted work keeps running. `send --wait` returns when the round finishes or needs answers.

| Status | Meaning |
| --- | --- |
| `0` | Success or admission; a successful explicit cancel. |
| `2` | Questions are pending. |
| `1` | Failure, cancelled work seen by `wait`, or a local wait timeout. |

A scripted conversation without a browser:

```text
export GENE_HARNESS_WORKSPACE=/path/to/project
gene-harness web &
id=$(gene-harness sessions create --title demo)
gene-harness --session "$id" send --wait "List the files in the workspace."
gene-harness --session "$id" transcript
```

## Recover a workspace

`gene-harness --workspace DIR --recovery` serves only the host-owned management pages: the plugin manager and settings, with no conversations. Use it when a plugin prevents normal startup.

Four offline commands repair a workspace without activating any plugin. They take the workspace lock, refuse to run while a host is running, and still repair interrupted durable state when they bootstrap:

| Command | Effect |
| --- | --- |
| `doctor` | Report composition and plugin problems; composition generations stay unchanged. |
| `enable ID`, `disable ID` | Enable or disable a stored or built-in plugin. |
| `restore ID` | Remove a stored override and restore the profile's built-in plugin. |

`auth reset` uses the running host when there is one and otherwise resets the credential offline under the lock.
