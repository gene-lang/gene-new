# Contributing to Harness

Read [architecture](docs/book/architecture.md) for owners and lifetimes and [protocol](docs/book/protocol.md)
for the response and record contract. Follow the repository's AGENTS.md.

## Source ownership

The static service table is runtime/runtime_services.gene. Loop construction and
resumption live in runtime/loop_services.gene; browser observers live in
web/observers.gene. Plugin APIs are plugin_api.gene and declared public/* modules.

Kernel imports have a per-module allowlist in kernel_boundaries_spec.gene.
The kernel facade has 45 exports; named test imports do not expand it. Keep
product implementations out of kernel/host and inject runtime callbacks.

Workspace persistence is split across composition_store, module_registry,
workspace_activation and workspace_repair. Keep their dependency direction
acyclic. Specs mirror source paths under tests/unit and tests/integration.

UI validation and outline generation operate on data. Runtime-dependent
rendering and action admission are separate modules. Browser reconciliation
receives handlers from its controller. Registered documentation stays with its
contributing plugin; do not merge chapters across owners.

## Verification

From examples/gene-harness, use ../../bin/gene test tests for the complete
package suite and select affected spec paths for focused checks. HTTP specs
need loopback listener access. The compiled browser and workspace-storage checks
run through tests/integration/web/client_contracts_spec.gene; Node executes the
emitted JavaScript while Gene owns the orchestration. See the
[test guide](tests/README.md) for focused commands and fixture conventions.

Edit [the event catalog](src/storage/event_catalog.gene) directly when changing
event definitions or payload validators. Preserve persisted names, versions
and ignorable flags unless explicitly changing the storage contract. Run the
storage and recovery specs after changing event schemas.
Keep the book current: a change to behavior updates the chapter section that
teaches it, and a new public function, type or protocol gets an `@doc` in its
`.doc.gene` sidecar (`gene doc build examples/gene-harness` reports entries
without one). Completed rollout checklists, measurement logs and migration
discussions belong in Git history rather than in the book.

## Changing what the model sees

Prompt rows, request items, repair hints and the response reader shape every
session, so a change there is judged on tasks it was not written from:

- Measure with the held-out evaluation, `probes/agent_eval.gene` (opt-in, billed;
  see its header). Run the Harness before and after the change with `--harness`
  and `--label`, then compare with `--report`. Use at least three runs per task;
  single runs of one task varied by 2x.
- Never write prompt text or a hint from a held-out task's transcript. Derive it
  from other sessions, then check the held-out tasks did not regress.
- Prefer a general mechanism to a spelling: a hint that reads the runtime (the
  names a namespace defines, the messages a type accepts, a signature from the
  reference) covers spellings no one has tried yet. Add a table entry only for a
  semantic trap the runtime cannot explain, and only when at least two different
  tasks hit it.
- Give guidance one owner. Language spellings live in the Gene working sheet
  (`src/builtin/gene_reference/sheet.gene`, every row tested), the response
  grammar in `core_response_format`, UI workflow in the UI book, and a plugin's
  rules in that plugin's prompt row. Do not restate a rule in a second row.
- A tolerance in the response reader goes on the list in `src/agents/response.gene`
  and in "Slips the reader tolerates" in the responses chapter.

## Tooling constraints

The current Gene web builder flattens output modules by source basename.
Imported browser modules must therefore have distinct filenames even when
they live in different directories (`client/state.gene` and
`client/ui/model.gene`, for example). Preserving directory identity in web
output is a tooling improvement to pursue in Gene; it requires no language
syntax change. Compile `client/main.gene` after changing its import graph.

Shell mode uses Gene's existing asynchronous subprocess pipes. Each persistent
shell occupies a captured-process worker until it closes; the current runtime
pool has 32 workers. A reusable persistent-process API with readiness-based
I/O would avoid dedicating workers to idle shells. This is a runtime/library
capability to develop if simultaneous shell sessions approach that limit.
The existing `stdout_chan` adapter also assembles a complete line before
delivery, independently of its captured-output cap. Shell mode bounds the
text it retains, but a bounded line adapter over `gene/io` byte readers would
also bound native buffering for long lines.

The kernel field guards inspect parsed Gene without evaluating it.
PipelineSyntax currently lacks a public child accessor, so the guards inspect
its canonical arrow spelling as inert tagged data. A read-only AST child API
and cycle-aware thaw diagnostics remain language-tooling follow-ups.

The web profile lacks the native `$order` API and full Unicode case-folding
parity. Spotlight currently compares UTF-8 bytes for deterministic ordering;
shared ordering and text APIs are standard-library follow-ups.
