# Gene Harness documentation

The book explains the Harness in reading order, one idea per `##` section. Start with the overview, then read the chapters you need.

| # | Chapter | Covers |
| --- | --- | --- |
| 1 | [Overview](book/overview.md) | what the Harness is, how a response works, how to load these docs |
| 2 | [Getting started](book/getting_started.md) | starting a workspace, the command line, offline recovery |
| 3 | [Turns and rounds](book/turns.md) | the turn loop, history, the budget, repair and stopping |
| 4 | [Writing a response](book/responses.md) | the response grammar, `Outcome`, `append_prompt`, attachments, patches, questions |
| 5 | [Objects](book/objects.md) | `workspace`, `manager` and `session` |
| 6 | [Discovery and docs](book/discovery.md) | `discover`, `doc`, publishing a chapter |
| 7 | [Writing a plugin](book/plugins.md) | the plugin descriptor, publishing, imports, history, the plugin manager |
| 8 | [Contribution registries](book/registries.md) | every row a plugin can contribute, seams, ordering |
| 9 | [Turn participants](book/participants.md) | turn callbacks, Outcome extensions, initiators |
| 10 | [Web components](book/web_components.md) | the UI component contract |
| 11 | [Plugin UI recipes](book/ui.md) | quickstart, forms, drafts, revisions, publication, configuration |
| 12 | [Cards](book/cards.md) | inline conversation cards and question views |
| 13 | [Themes and appearance](book/theming.md) | tokens, themes, guards |
| 14 | [The browser client](book/web_client.md) | the conversation page, views, sidebar, Spotlight, editor |
| 15 | [Notifications](book/notifications.md) | publishing, keys, actions, the inbox |
| 16 | [Media and images](book/media.md) | attachments, documents, image generation |
| 17 | [Voice](book/voice.md) | speech engines, spoken prompts and replies |
| 18 | [Computer use](book/computer.md) | targets, observe and act, recovery |
| 19 | [Channels (Slack)](book/channels.md) | transports, routes, delivery |
| 20 | [Providers, models and effort](book/providers.md) | choosing and configuring the model |
| 21 | [Settings](book/settings.md) | scopes, groups, plugin settings |
| 22 | [The workspace manager](book/manager.md) | many workspaces from one root |
| 23 | [Triggers](book/triggers.md) | schedules and heartbeats |
| 24 | [Sub-agents](book/delegation.md) | child sessions and results |
| 25 | [Commands, shell and REPL](book/operator_input.md) | `/run`, `/sh`, `/view`, input modes |
| 26 | [Quick decisions and check-ins](book/decisions.md) | the decision service and round check-ins |
| 27 | [Logging](book/logging.md) | records, types, levels, sinks |
| 28 | [Architecture](book/architecture.md) | owners, lifetimes, storage, source map |
| 29 | [Records and wire contracts](book/protocol.md) | durable records, model call, HTTP and event stream |

The API reference (the functions and objects bound in a response, the plugin functions, the plugin contract and the helper modules under `src/public/`) is generated from the source into `build/docs/`. `gene doc build examples/gene-harness` writes it, and `gene doc show <id> --corpus examples/gene-harness` reads one page. Files from the earlier hand-written documentation are kept in `archive/`, which git ignores.
