# Overview

Gene Harness runs durable conversations in a project workspace. In each turn
the model answers with Gene source, the Harness evaluates it, and the final
value decides what happens next. The operator sees the code, the labeled
results, progress, questions, and live output. The Harness is a Gene package,
and workspace plugins extend a conversation without changing the language.

## A response

A response is Gene source: forms and `#` comments. Keep prose in comments. An
uncommented prose line next to code fails the turn, either as an undefined
symbol (`Here is more prose`) or as a read error (an apostrophe starts a
character literal). A response with no code line at all is taken as the final
reply, `(Outcome ^^done ^reply text)`.

The response may call the standard library, use `workspace/root` for the
workspace directory, and call the functions that plugins contribute. Output
for the next request goes through `(append_prompt "label" value)`. The label
must be a literal string of lowercase letters, digits, and `_`.

The last value is the outcome:

- `(Outcome ^^done ^reply "...")` ends the turn. The reply must not be empty,
  and a done outcome rejects `^prompt` and `^questions`.
- `(Outcome ^prompt "...")` continues at once: the prompt is the next model
  request, labeled `[N.result]`. A continuing outcome needs a prompt or at least
  one `append_prompt` item.
- `(Outcome ^questions [{^id "db" ^prompt "Which database?"}] ^reply "...")`
  waits. The next request is sent after the operator answers.
- Any other final value becomes `(Outcome ^prompt value)`. A response that ends
  in `42` continues the turn with the prompt `42`.

A response that raises, cannot be read, or breaks one of the rules above is an
error, not an outcome. The error message goes into the next request under
`[N.error]`, followed by a `[repair]` hint when the Harness has one for that
message. After three consecutive failed turns the round stops as failed.

Edit files with an apply-patch block after the code, not with shell
redirection. The patch applies before the code runs; its paths are relative to
the workspace, and a patch that fails skips the code and reports `[N.patch]`.
An attachment (`<<<name END`, raw lines, `END`) comes after the code too, and
`(attachment "name")` reads it. No code may follow the first block.

## Getting help

`discover` and `doc` are bound in every response:

- `(discover "topic")` searches documentation and capabilities by name,
  summary, and tag; every query word must match. It returns
  `{^matches [...] ^total n ^next_offset n}`. Narrow with `^kind "docs"` or
  `^kind "functions"`, or with `^owner "plugin_id"`; page with `^limit` (1 to
  100) and `^offset`.
- `(doc "id")` returns the text of one documentation page. An id is either a
  chapter that a plugin registers (`gene/overview`, `harness/objects`,
  `harness/cards`) or a page of this book and its reference: `(doc "index")`
  lists them, `(doc "book/<chapter>/<section>")` loads one section, and
  `(doc "lib/<module>/<name>")` loads one API entry. An unknown id raises an
  error that lists the registered ids; `(discover "topic" ^kind "docs")` finds
  the chapter for a topic. The book and reference pages are built from the
  Harness package on first use, which takes a few seconds.

A function a workspace plugin contributes is callable in response code, in
`/run`, and in the REPL once the plugin is active.

## Writing a plugin

A workspace plugin is a Gene module with an `init` function that returns a
`Plugin`. It imports the shared plugin contract and the public helpers by
package-relative path:

```gene
(import Plugin PluginHost ^from "src/plugin_api.gene")
(import append_prompt show_card ^from "src/public/response.gene")
```

These two files and the other modules under `src/public/` are the plugin SDK;
a plugin cannot import other Harness modules. This corpus's reference covers
`src/plugin_api.gene`, `src/public/`, and `src/agents/outcome.gene`.
`Outcome` is not imported: the Harness binds it, with `append_prompt` and
`attachment`, in every response.

## Where to read next

Each chapter is a page of short sections; load the section you need.

- **Running it:** [Getting started](getting_started.md) starts a workspace and shows the command line; [The workspace manager](manager.md), [Settings](settings.md) and [Providers](providers.md) configure it.
- **How a conversation works:** [Turns and rounds](turns.md) is the loop; [Writing a response](responses.md) is the grammar a model must follow; [Objects](objects.md) and [Discovery](discovery.md) are the names and help calls available inside a response.
- **Extending it:** [Writing a plugin](plugins.md), [Contribution registries](registries.md) and [Turn participants](participants.md) cover plugin code. [Web components](web_components.md), [UI recipes](ui.md), [Cards](cards.md) and [Themes](theming.md) cover what plugins show.
- **Features:** [The browser client](web_client.md), [Notifications](notifications.md), [Media and images](media.md), [Voice](voice.md), [Computer use](computer.md), [Channels](channels.md), [Triggers](triggers.md), [Sub-agents](delegation.md), [Commands, shell and REPL](operator_input.md) and [Quick decisions and check-ins](decisions.md).
- **How it is built:** [Architecture](architecture.md), [Records and wire contracts](protocol.md) and [Logging](logging.md).

The reference lists the callable surface: the functions and objects bound in a response, the plugin functions, the plugin contract (`src/plugin_api.gene`) and the helper modules under `src/public/`.

## Managing workspaces

The `gene-harness` launcher serves the manager and a workspace's web UI. The
manager keeps its root at `$HOME/.gene-harness-root` by default and hosts the
managed workspaces under `ROOT/workspaces`. A workspace's `web` command starts
its UI; provider configuration and port preferences stay with the workspace.
