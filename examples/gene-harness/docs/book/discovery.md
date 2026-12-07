# Discovery and docs

This chapter covers finding what a Harness can do and reading how: `(discover "topic")` searches the active documentation and capabilities, `(doc "id")` loads one chapter, and a plugin makes itself findable by contributing ordinary rows with a summary and tags. After it you can search, page through results, and publish a plugin's manual so a model finds it on demand instead of carrying it in every request.

The request carries execution rules and brief orientation, never every manual or function signature. Both helpers are bound in every response, in `/run` and in the REPL.

## Search with discover

```gene
(discover "ui")
(discover "forms" ^kind "docs")
(discover "register" ^kind "functions")
(discover "line_counter" ^owner "line_counter" ^limit 5 ^offset 5)
```

| Argument | Meaning |
| --- | --- |
| query | Optional string, default empty. Every whitespace-separated word must match. An empty query lists everything. |
| `^kind` | One of `docs`, `functions`, `commands`, `input_modes`, `providers`, `image_generators`, `hooks`, `web_components`, `seams`; empty searches all. |
| `^owner` | Exact id of the contributing plugin; empty searches all. |
| `^limit` | 1 to 100, default 12. |
| `^offset` | 0 or more, default 0. |

An unknown kind fails with `unknown discovery kind bogus; use ["docs" "functions" ...]`, and a bad paging value with `discover requires limit 1–100 and offset >= 0`.

> **Why:** Discovery is substring search over metadata, not semantic search or a service. A narrow word such as a function name finds it; a sentence of unrelated words matches nothing.

## Matching and results

Matching is case-insensitive. Each query word must appear in the text made from the row's kind, owner, key, `summary`, `doc`, `hint`, hook `point`, `tags` and `docs`. The scan runs through the kinds in the order listed above and through each registry's rows in order.

```gene
(discover "double")
# {^matches [{^kind "functions" ^name "double_number" ^owner "double_numbers"
#             ^summary "Double a number." ^docs [] ^tags []
#             ^signature {^shape_known true ^execution ordinary
#               ^positional [{^name "value" ^required true ^has_default false ^type "Any"}]
#               ^named [] ^rest nil ^result nil}}]
#  ^total 1 ^next_offset nil}
```

`total` counts every match; `next_offset` is the offset for the next page, or nil on the last. Continue with the same query and filters and that offset:

```gene
(let first (discover "bicycle" ^limit 1))
(discover "bicycle" ^limit 1 ^offset first/next_offset)
```

When `^kind` is empty or `docs` and `^owner` is empty, a non-empty query also searches the built Harness book and reference index. Those pages come after registered rows, with kind `docs`, the index title as `name`, and the index summary; an id a registered chapter already uses is skipped. An empty query lists registered rows only. The fallback reads the index's title and summary lines, never a page body, and is skipped when the host has no corpus.

Each match has `kind`, `name`, `owner`, `summary`, `docs` and `tags`. The summary is the row's `summary`, else its `doc`, `hint` or hook `point`, cut to 240 bytes. Functions add their captured `signature`, commands their `usage`, web components their `slot`. Discovery never executes a callback or renderer, and it neither loads a docs row's body nor returns its path.

> **Watch out:** `discover` and `doc` are reserved names: a function row called `doc` fails with `registry functions key doc is reserved by the host`, so a plugin cannot advertise a signature that differs from the shared binding.

## Read a chapter with doc

`(doc "id")` returns the text of one chapter:

```gene
(doc "line_counter/usage")   # "Call (count_lines text). Blank lines do not count."
```

An unknown id raises an error that lists the valid ones:

```text
unknown documentation nothere; valid chapters: gene/overview, harness/objects, ...
Use (discover "topic" ^kind "docs") to find the relevant chapter.
```

A docs row holds its body as `text` or reads a file from `path` when the chapter is loaded.

`doc` also serves the pages of this book and its API reference, which are not registered chapters: `(doc "index")` is the index, `(doc "book/<chapter>/<section>")` is one section, and `(doc "lib/<module>/<name>")` is one reference entry, for example `(doc "lib/src/api/media/media_list")`. The Harness builds these pages from its own package into `.gene-harness/docs/<key>/` the first time they are needed (the web host starts the build at startup), keeps one corpus per package version, and reads from it afterwards. A page that does not exist raises `unknown documentation <id>`. `(doc "gene/overview")` is the language overview; Gene's own book loads with `($docs/show "<chapter id>")` or `gene doc show`, and `$docs/index` lists it.

## Publish a chapter

A plugin contributes a `docs` row with a summary and tags, and links to it from its functions with `^docs`:

```gene
(host .PluginHost:contribute "docs"
  {^name "line_counter/usage" ^summary "Counting nonempty lines in workspace files."
   ^tags ["files" "lines"]
   ^text "Call (count_lines text). It returns the number of nonempty lines."})
(host .PluginHost:contribute "functions"
  {^name "count_lines" ^doc "Count nonempty lines."
   ^tags ["files" "lines"] ^docs ["line_counter/usage"] ^fn count_lines})
```

A row needs `name` and exactly one of `^text` or `^path`; a plugin from the workspace uses `^text`, or an absolute `^path`. `^summary` is a string; `^tags` and `^docs` are lists of nonempty strings; the host rejects other types. All three are optional on every contribution row, not only docs, and a function's `doc` is the fallback summary, so a row with no metadata is still found.

Name chapters with the plugin id as a prefix. Put short behavioral rules in `prompt` rows and manuals, catalogs and tutorials in docs rows. No central catalog exists to update: rows are the index.

Built-in plugins register chapters with `contribute_doc host name summary path ^tags ^docs` and `contribute_text_doc host name summary text` from `src/public/documentation.gene`, for example `harness/objects` from `core_commands` and `harness/plugins` from `plugin_admin`. The call sites are the `contribute_doc` uses under [core_commands.gene](../../src/builtin/core_commands.gene).

## Leases and lifetime

Both helpers read the composition snapshot leased for the turn. A plugin replaced during a turn cannot change that turn's catalog or chapters; the next turn sees the new rows. Disabling or retiring a plugin removes its rows and chapters, so a chapter exists only while its owner is enabled:

```gene
(disable_plugin "repl")
(discover "repl" ^owner "repl")   # total 0, on the next turn
(doc "harness/repl")              # raises: unknown documentation
```
