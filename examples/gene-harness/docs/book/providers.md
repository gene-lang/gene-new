# Providers, models and effort

This chapter chooses and configures the model that answers a Harness conversation: which provider (Claude Code, Anthropic, ChatGPT, OpenRouter, DeepSeek, a local endpoint), which model, and how much reasoning effort. It starts with how to choose, then covers each provider's setup and limits, the model catalog, and the errors you can see.

A **provider** is a plugin row that sends a prepared request to one transport. A **connection** is that provider's current account and readiness. A **selection** is `provider + model + effort`; a model ID alone is ambiguous because the same model through two connections is two choices.

## Choose a provider, model and effort

Four ways, from broadest to narrowest. Pick one:

```text
gene-harness web --workspace DIR --provider claude --model sonnet --effort high
```

```gene
# <workspace>/.gene-harness/config.gene: saved for this workspace
(serde_v1 {^provider "anthropic" ^model "claude-sonnet-5-5" ^effort "high"})
```

```text
/model anthropic/claude-sonnet-5-5     # this conversation only; /model default removes the pin
/effort high                           # this conversation only; /effort auto
```

```text
export GENE_HARNESS_PROVIDER=openrouter GENE_HARNESS_MODEL=... GENE_HARNESS_THINKING_EFFORT=medium
```

The Settings screen (Models group) writes the saved form for you, and the shared default for every workspace goes in `models.gene` (see [Shared models.gene](providers.md#shared-models-gene-endpoints-and-presets)). With nothing chosen, Harness picks a ready provider itself.

> **Watch out:** a `--provider`, `--model` or `--effort` launch flag pins that value for the host. Choosing a different one for a conversation fails with `provider is fixed by this host's launch or profile settings` (or `model …`, `effort …`). Remove the flag, or change the choice to match.

## Which choice wins

Provider, from first to last:

| Order | Source |
| --- | --- |
| 1 | an internal profile pin, then the `--provider` launch flag |
| 2 | the conversation's `/model` choice or the workspace's saved `provider` |
| 3 | the shared default in `models.gene` |
| 4 | `GENE_HARNESS_PROVIDER` |
| 5 | automatic selection |

Model and effort follow the same order (flag, conversation or workspace, shared default, `GENE_HARNESS_MODEL` / `GENE_HARNESS_THINKING_EFFORT`), and only a value that belongs to the chosen provider applies: a saved or default model for another provider never leaks into this one. If nothing names a model, the provider's own default is used (table below). Empty or blank values count as unset. Triggers carry their own `model_settings` and never inherit the creating conversation's choice ([Triggers](triggers.md)).

> **Why:** an explicit launch flag outranks saved settings so a one-off launch never has to edit a workspace, and saved settings outrank the ambient environment so a stray shell variable cannot override a deliberate choice.

**Automatic selection** looks only at ready connections. It prefers `plan` or `local` billing, then `unknown`, then `metered`, and breaks ties by the built-in rank: Claude Code, ChatGPT, Anthropic, OpenRouter, DeepSeek, then endpoints from `models.gene`. A named provider that is not ready stops the round with `<profile> cannot run: <reason>`; Harness never silently falls back to another.

A model ID that is not in the catalog is accepted as *unverified*: it runs with a 128,000-token context window and unknown image support unless the workspace `context_window` setting caps it.

## Providers at a glance

| Provider | Connection | Credentials | Default model | Billing | Auto rank |
| --- | --- | --- | --- | --- | --- |
| `claude` | installed Claude Code CLI | Claude Code's own login | `sonnet` | plan or metered, as Claude Code reports | 0 |
| `chatgpt` | public Responses API | **Continue with ChatGPT** on the Models page | first listed model, else `gpt-6.1-sol` | plan | 1 |
| `anthropic` | Anthropic Messages API | `ANTHROPIC_API_KEY`, else an `ant` Console login | `claude-sonnet-5-5` | metered | 3 |
| `openrouter` | OpenRouter chat completions | `OPENROUTER_API_KEY`, then `OPENROUTER_KEY`, then the Models page sign-in | `OPENROUTER_MODEL`, else `deepseek/deepseek-v4.1-flash-1017` | metered | 4 |
| `deepseek` | DeepSeek chat completions | `DEEPSEEK_API_KEY` | `deepseek-flash` | metered | 5 |
| `offline` | none | none | `offline` | | |
| `scripted` | none | none | `scripted` | | |

Connections report `ready`, `sign_in_required`, `expired` or `unavailable`, with a reason and billing class (`plan`, `metered`, `local` or `unknown`). A model list is catalog metadata, not proof you may run every model. Sign-in records for ChatGPT and OpenRouter live in `~/.config/gene-harness/` (owner-only); `GENE_HARNESS_AUTH_HOME` selects another directory.

`offline` and `scripted` make no network call. `--offline` (or `GENE_HARNESS_OFFLINE=1`) runs the offline profile, which finishes every round with a fixed reply; `--script FILE` replays a list of responses and fails with `scripted provider exhausted` when they run out. Use them for UI checks and tests, not for authoring.

## Use a Claude subscription (Claude Code CLI)

Install a current Claude Code and sign in outside Harness, then pick the provider:

```text
claude auth login
claude auth status
gene-harness web --workspace /path/to/project --provider claude
```

Claude Code owns login, refresh and billing; Harness never reads or refreshes its tokens. The model is a CLI alias or exact ID (`sonnet`, `opus`, `haiku`, `fable`); `--model` overrides it. If `claude` is not on `PATH`, set `GENE_HARNESS_CLAUDE_COMMAND` to the executable (a path, not a shell command or argument string).

Harness uses the CLI only as a text generator: it passes its own system prompt, disables tools, MCP, hooks, slash commands and session persistence, sets one turn, and keeps ownership of history and evaluation. It does not bypass permissions, and the subprocess is not a Gene filesystem sandbox.

Limits of this transport:

- The CLI takes one prompt, so Harness serializes the history into it. System plus prompt must stay under 128 KiB; past that the round fails with `Claude CLI prompt exceeds 128 KiB; use the anthropic provider for larger contexts`.
- Prompts are process arguments, so local process inspection can see them.
- Captured output is limited to 2 MB. The CLI controls its own token budget; Harness's output budgets are not forwarded.
- Cancelling the round cancels the subprocess. The default timeout is 600 s.

> **Watch out:** `GENE_HARNESS_CLAUDE_COMMAND` names one executable, not a shell command or an argument string. Harness builds the arguments itself, and it never uses Claude Code's bare mode, which would skip the OAuth login the subscription depends on.

## Use the Anthropic API

```text
export ANTHROPIC_API_KEY=sk-ant-...
gene-harness web --workspace DIR --provider anthropic
```

Without an API key, Harness uses an existing `ant auth login` Console profile (`ANTHROPIC_PROFILE` selects one, `GENE_HARNESS_ANT_COMMAND` the executable) and calls `ant auth print-credentials --access-token`, so `ant` owns the refresh. The key wins when both exist. Both are metered, and Claude Code's subscription tokens are never accepted: a key that starts with `sk-ant-oat` is refused with `ANTHROPIC_API_KEY must be an API key, not a Claude subscription token`.

The adapter sends the instructions as the system prompt and the history as user and assistant messages to `https://api.anthropic.com/v1/messages`, buffers the stream until it completes, keeps the text blocks and ignores thinking blocks. The last two assistant messages carry `cache_control` checkpoints, so everything before the previous reply stays cached. Streamed responses are limited to 8 MiB.

Effort uses adaptive thinking and `output_config.effort`. `none` needs a verified thinking-off form: Sonnet 5.5 uses `between_tools` and Haiku 5.5 uses `disabled`. Opus 5.5 and Fable 5.1 have none, so `none` resolves to `low` for them. An unfamiliar model rejects an explicit `none` with `Thinking off is not verified for this Anthropic model; choose Auto or a supported effort.`

## ChatGPT, OpenRouter and DeepSeek

- **ChatGPT**: open the Models page (`/models` on the host) and choose **Continue with ChatGPT**. Sign-in needs both a valid identity and the granted plan scopes; identity alone does not authorize inference. The page also offers account selection, reauthorization and sign-out. Requests use the public Responses API with `store false` and omit output budgets. A changed account stops a round rather than using another account's credentials.
- **OpenRouter**: set `OPENROUTER_API_KEY` (or `OPENROUTER_KEY`), or **Connect OpenRouter** on the Models page. Reasoning effort is sent as `reasoning.effort`.
- **DeepSeek**: set `DEEPSEEK_API_KEY`. `deepseek-flash` (DeepSeek V4.1 Flash, text and images) is the default and `deepseek-v4-pro` the other built-in model; efforts are `none`, `low`, `high`, `max`.

## Reasoning effort

The portable ladder, lowest to highest:

```text
none → minimal → low → medium → high → xhigh → max
```

`auto` (the default) uses the model's advertised default effort, or sends none when no default is known. A supported level passes through. An unsupported portable level resolves **down** to the nearest supported level, or to the lowest supported one when nothing lies below. Native levels such as `ultra` need explicit model support. The UI shows requested and effective effort when they differ. Levels are not equivalent reasoning budgets across vendors.

## Output token budgets

Request adapters reserve output tokens by effective effort, capped by the model's `max_output`. An explicit budget on a call (a compaction summary has one) wins within that cap.

| Effort | Reserve |
| --- | --- |
| none, minimal, low, unset | 8,192 |
| medium | 16,384 |
| high | 32,768 |
| xhigh | 65,536 |
| max, ultra | 128,000 |

The reserve covers thinking too. A token-limited or otherwise incomplete response is an error even if the partial text reads as valid Gene; only complete, successful responses reach evaluation. The ChatGPT and Claude CLI transports use their own limits.

## Shared models.gene: endpoints and presets

`<manager root>/.gene-harness/models.gene` is inert data with the shared default, custom endpoint providers, model overrides and presets. The manager root is the Harness `--root`, then `GENE_HARNESS_ROOT`, then `~/.gene-harness-root` ([Workspace manager](manager.md)). It holds credential references, never secrets.

```gene
(serde_v1
  {^version 1
   ^default {^provider "local" ^model "example-model" ^effort "auto"}
   ^providers
     [{^name "local" ^adapter "openai_chat"
       ^base_url "http://127.0.0.1:11434/v1"
       ^credential {^env "LOCAL_API_KEY"}
       ^^discover
       ^models [{^id "example-model" ^window 128000}]}]
   ^models []
   ^presets [{^name "local-default" ^provider "local" ^model "example-model" ^effort "auto"}]})
```

| Entry | Fields |
| --- | --- |
| top level | `version` (1), `default`, `providers`, `models`, `presets` |
| provider | `name`, `adapter`, `base_url`, optional `credential`, `discover`, `models` |
| credential | exactly one of `{^env "VAR"}` or `{^command ["exe" "arg"]}` |
| model | `id`; `provider` for top-level overrides; optional `label`, `rank`, `window`, `max_output`, `input`, `efforts`, `default_effort`, `hidden`, `effective_percent`, `prompt_limit_bytes`, `pricing` |
| preset | `name`, `provider`, `model`, optional `effort` |

Adapters: `openai_chat`, `openrouter_chat`, `deepseek_chat`, `openai_responses`, `anthropic_messages`. A new wire protocol needs a provider plugin. Provider names cannot reuse a built-in (`chatgpt`, `claude`, `anthropic`, `openrouter`, `deepseek`, `offline`, `scripted`). `base_url` must be HTTP(S) without credentials, query or fragment; an endpoint on `localhost` or `127.0.0.1` reports `local` billing. Unknown fields are rejected per entry, a malformed file is reported without stopping the host, and an invalid default needs a fix or an explicit selection.

Model fields merge as file overrides, then discovery, then built-in metadata. The Models page and **Set as default** save atomically under `models.lock` with an expected digest; a stale save fails with `revision_conflict` (`Models settings changed; refresh and review before saving.`). Hand edits are safe but skip the lock. File-defined providers reactivate when the file changes.

## The catalog and discovery

The models plugin keeps a cached, immutable catalog of connections and models. Startup, **Refresh** and background retries update it; reading a status or listing models never makes an inference call. Healthy connections refresh daily. Non-ready or stale ones retry after 30 s, backing off to five minutes. A 401 expires the cached connection.

Model code lists the catalog with `list_models`:

```gene
(list_models ^provider "anthropic" ^q "sonnet" ^limit 20)
# ready, visible models with efforts, context and output limits, billing, and next_offset
```

`limit` is 1-200 (default 50); page with `^offset`. `/model` shows or sets the conversation's choice (`/model provider/model`, a preset name, or `default`), and `/effort [auto | level]` does the same for effort.

## One selection per round

Admission resolves provider, model, effort, model metadata and transport identity once and stores them; compaction, image checks and inference use that selection for the whole round. Changing the picker, workspace settings, shared default or catalog affects later rounds. If the endpoint, adapter, credential source, account or billing identity changes mid-round, the round stops with `<provider> connection changed; start a new round to use it` instead of sending work through another connection. A deliberate continuation is a new admission and may choose a different model; delegated children keep the parent's connection.

## Provider errors

Provider failures are summarized; raw API bodies and CLI stderr never enter the transcript, and credentials never enter prompts or saved state. Typical messages:

| Message | Fix |
| --- | --- |
| `<profile> cannot run: <reason>` | the chosen connection is not ready; open the Models page and sign in or refresh |
| `anthropic 401: provider request failed Request: req_…` | status and request ID only; check the key or login and the account's limits |
| `anthropic 402: API credits are insufficient. Review this connection's billing or workspace limit.` | add credit or change connection |
| `openrouter 429: provider request failed` | status only; check the account and rate limits |
| `<provider> response did not finish its turn; incomplete output was not executed` | the output budget ran out or the model stopped early; raise the effort (a larger reserve) or shorten the task |
| `Claude CLI timed out; incomplete output was not executed` | raise `provider_timeout_ms` |
| `Claude CLI request failed; check claude auth status, model access, and subscription/API usage limits` | sign in again |
| `Cannot start Claude Code; install or update claude` | install it, or set `GENE_HARNESS_CLAUDE_COMMAND` |

`provider_timeout_ms` (workspace setting, default 600000, 1 to 86,400,000) bounds each provider attempt ([Settings](settings.md)). Refusals, tool-use stops and incomplete turns are errors for every provider.

## Write a provider plugin

A provider is a `providers` row. It needs `name`, `doc`, `configure`, `prepare` and `send` (otherwise: `a provider row needs name, doc, configure, prepare and send`); add `connection` and `models` for discovery:

```gene
(host .PluginHost:contribute "providers"
  {^name "echo" ^doc "Echo the last request."
   ^configure (fn [model effort timeout] {^model (?? model "echo") ^effort "none" ^timeout_ms timeout})
   ^prepare (fn [call] {^text call/messages/0/content})   # model-visible input, never credentials
   ^send (fn [prepared] {^text prepared/text})})          # credentials resolve here, at the transport
```

`send` returns `{^text ...}` (and optional `^usage`), or `{^^timeout}`. Raise `ProviderError` for failures. Optional fields: `builtin_models`, `transport` (`{^adapter ^base_url ^credential ^billing}`, part of the connection identity), `capabilities`, `auto` (the automatic rank) and `catalog_default`. See [Plugins](plugins.md) for rows and registries.
