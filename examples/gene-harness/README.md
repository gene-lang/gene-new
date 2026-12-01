# Gene Harness

Gene Harness runs durable conversations in a project workspace. The model responds with Gene code. The operator sees the code, labeled results, progress and final replies, questions, and expandable live output inside each turn.

Code uses the standard library and workspace plugin functions directly. File edits use an apply-patch block. Run the process in an OS sandbox when you want isolation.

## Documentation

The documentation is a book plus a generated API reference, built the way Gene's own documentation is.

| Need | Chapter |
| --- | --- |
| Start a workspace and use the command line | [Getting started](docs/book/getting_started.md) |
| How a conversation turn runs, and what a model must write | [Turns](docs/book/turns.md), [Responses](docs/book/responses.md) |
| Author a workspace plugin | [Plugins](docs/book/plugins.md), [Registries](docs/book/registries.md) |
| Add UI to a workspace | [Web components](docs/book/web_components.md), [UI recipes](docs/book/ui.md), [Cards](docs/book/cards.md) |
| Manage several workspaces | [The workspace manager](docs/book/manager.md) |
| Choose models and providers | [Providers](docs/book/providers.md) |
| Owners, lifetimes and module responsibilities | [Architecture](docs/book/architecture.md) |

[`docs/README.md`](docs/README.md) lists every chapter. The reference (the functions bound in a response, the plugin contract, the helper modules) is generated from the source:

```text
bin/gene doc build examples/gene-harness
bin/gene doc index --corpus examples/gene-harness
bin/gene doc show book/overview --corpus examples/gene-harness
```

A plugin author's runnable starting points are the [project audit example](website/examples/project_audit/README.md), the [project board example](examples/project_board/README.md) and the [review notifier example](examples/notifications/README.md).

## Start

```text
examples/gene-harness/bin/gene-harness web --workspace /path/to/project
```

Open the Browser URL printed at startup. `gene-harness manager` opens the workspace manager, which runs many workspaces from one root. See [Getting started](docs/book/getting_started.md).

## Tests

Run commands from `examples/gene-harness` with the repository's Gene binary:

```text
../../bin/gene test tests
../../bin/gene test tests/integration/agents/discovery_spec.gene --name "keeps manuals"
```

[tests/README.md](tests/README.md) explains the layout and the fixtures. A full run takes about an hour; run it in the background with a log. The Harness specs use a release `bin/gene`.

## Code organization

[CONTRIBUTING](CONTRIBUTING.md) covers source ownership, checks and tooling constraints. [Architecture](docs/book/architecture.md) describes owners and lifetimes, and [Records and wire contracts](docs/book/protocol.md) specifies response and record contracts. Plugins import the shared contract (`src/plugin_api.gene`) and the declared SDK helpers under `src/public/`; implementation modules remain private.
