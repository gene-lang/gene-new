# Writing a response

This chapter gives the grammar of one model response: what you may write, how the Harness reads it, which names are bound, and what each error message means. After it you can write a first response that finishes, continues, asks, edits files, or carries a raw body, and you can read a `[repair]` hint and fix the next response.

A response is Gene source. The Harness evaluates its forms, and the last value is the outcome that decides what happens next. How that outcome drives the conversation (requests, rounds, budgets) is in [Turns and rounds](turns.md). The first page of the book, [Overview](overview.md), summarizes the same rules.

## A response in one look

A response is `#` comments and forms, then at most one attachment or patch block. The last value is the outcome:

```gene
# goal: list the project and look at it next turn
(append_prompt "files" ($fs/list_dir workspace/root))
(Outcome ^prompt "Review the files above." ^reply "I listed the project files.")
```

The three outcomes you write most:

```gene
(Outcome ^^done ^reply "Finished.")
(Outcome ^prompt "Check the test result." ^reply "I ran the tests.")
(Outcome ^questions [{^id "db" ^prompt "Which database?"}] ^reply "I need a database choice.")
```

A response that edits a file adds a patch block after the code:

```text
# goal: add a greeting file, then finish
(Outcome ^^done ^reply "Added greeting.txt.")
*** Begin Patch
*** Add File: greeting.txt
+hello
*** End Patch
```

> **Why:** the response is one source file, so the Harness can read it without a wrapper format, report errors by line, and let code and file edits arrive in a single turn.

## Forms and comments only

A response contains Gene forms and `#` comments. Prose that is not a comment fails the turn, either as `undefined symbol: Here` or as a read error:

```gene
# Fine: prose lives in comments.
(Outcome ^^done ^reply "Four.")
```

```text
Here is more prose
(Outcome ^^done ^reply "Four.")
```

The second response fails with `[N.error] line 1:` and the message `undefined symbol: Here`, followed by `Return executable Gene code only. Put any prose preamble in # comments; evaluation stopped at this symbol.`

- Line 1 of an error report is the first line of your response, so a reported line number is the line you wrote.
- An apostrophe in uncommented prose starts a character literal and fails the reader: `read_all: character literal must contain one Unicode scalar value`.
- Never wrap the response in Markdown fences or JSON. A single fence that surrounds the whole response is removed, and nothing else is.
- Console output (`($println value)`) goes to the operator's console, never into the next request. Put what the next turn needs in `append_prompt`.

> **Watch out:** a direct question is still a turn. Answer with `(Outcome ^^done ^reply "answer")`, not bare text. A response with no code at all is rescued ([Plain text is a final reply](#plain-text-is-a-final-reply)), but a response that mixes code and prose is not.

## The last value is the outcome

The value of the last form is the outcome. Build it with `Outcome`, which the Harness binds in every response:

| Last value | What happens |
| --- | --- |
| `(Outcome ^^done ^reply "text")` | The round ends and the reply is shown. |
| `(Outcome ^prompt "text")` | The turn continues. The prompt is the next request, labeled `[N.result]`. |
| `(Outcome ^reply "text")` after `append_prompt` calls | The turn continues; the appended items are the next request. |
| `(Outcome ^questions [...])` | The round waits for the operator. |
| any other value `v` | Treated as `(Outcome ^prompt v)`. A response that ends in `42` continues with the prompt `42`. |

`(Outcome ^prompt "text" ^reply "progress")` shows `progress` beside the turn heading; give every non-final outcome a short plain-text `^reply`.

Only the last value counts. An `Outcome` built earlier is an ordinary value and has no effect, and so is any other value a form returns. A read written as a bare form that is not the last, such as `(doc "harness/ui")` followed by more code, is discarded: the next request carries a `[N.discarded_reads]` item naming its line. Wrap each read you want to see in `append_prompt`.

> **Why:** a plain value continues rather than fails so that a response such as `($fs/read_text "notes.txt")` is a complete, useful turn.

## Outcome fields and valid combinations

`Outcome` has six fields. The Harness checks them after your code has run:

| Field | Type | Meaning |
| --- | --- | --- |
| `^done` | Bool | `^^done` finishes the round. Needs a non-empty `^reply`. |
| `^prompt` | any | The next request. A string is sent verbatim; any other value is printed as Gene data. |
| `^reply` | Str | Operator-facing text: the final answer, or one short progress sentence. |
| `^questions` | list | A batch of one to eight questions ([Ask questions](#ask-questions)). |
| `^attention` | Bool | `^^attention` flags the session for the operator. |
| `^extensions` | map | Data owned by active plugins, under keys such as `{^voice/audio_reply "text"}`. |

Rejected combinations, with the error text that goes into `[N.error]`:

| You wrote | Error |
| --- | --- |
| `^^done` with an empty or missing `^reply` | `done Outcome requires a non-empty reply` |
| `^^done` with `^prompt` or `^questions` | `done Outcome rejects prompt and questions` |
| no `^done`, no `^questions`, empty `^prompt`, no `append_prompt` items | `continuing Outcome requires a prompt or append_prompt items` |
| a field that does not exist, such as `^foo` | `Outcome has no field 'foo'` |

A `^^done` outcome that comes with appended items drops them. A done outcome in a turn that queued a plugin change or produced media is turned into a continuation instead: the next request carries `[N.plugins]` or the media, plus a `[N.plugin_notice]` item saying `Done was deferred because this turn produced new context.`; read it, then finish.

Extension fields: a plugin declares them, and the keys are `owner/name`. A short spelling that the host declares (`wait`, `result`, `wake_on_questions`, `audio_reply`) may be written directly in `Outcome`. An unknown key fails with `Unknown Outcome extension X; use an active owner's declared field.`, and supplying both spellings fails with `Outcome supplies both X and its short spelling Y.` The owning chapters ([Delegation](delegation.md), [Voice](voice.md), [Participants](participants.md)) define each field.

## Append labeled results

`(append_prompt "label" value)` adds one labeled item to the next request and returns `value`. The label must be a literal string matching `[a-z0-9_]+`:

```gene
(append_prompt "files" ($fs/list_dir workspace/root))
(append_prompt "files" ($fs/list_dir "src"))
(Outcome ^prompt "Compare the two listings." ^reply "I listed both folders.")
```

The next request carries each item under a header that ties it back to the code:

```text
[7.files] line 1: (append_prompt "files" ($fs/list_dir workspace/root))
["a.txt" "src"]
[7.files#2] line 2: (append_prompt "files" ($fs/list_dir "src"))
["main.gene"]
[7.result] line 3: Outcome ^prompt
Compare the two listings.
```

- The id is `<turn>.<label>`; a repeated label gets `#2`, `#3`. Use the id with `recall`.
- A string value is sent verbatim; any other value is printed as Gene data.
- The header shows the form, cut to 100 characters. An item that a plugin function appends reads `fn <name>` instead of a line.
- Items appear in call order, after the patch result and before the outcome's prompt.

> **Watch out:** a computed label fails. `(append_prompt label 1)` raises `append_prompt requires a literal label and a value`, and `(append_prompt "Bad Label" 1)` raises `append_prompt label must match [a-z0-9_]+`, both with the response line. Use a literal such as `"files"`.

A plugin function that runs inside the turn calls the helper from `src/public/response.gene` instead; its label may be computed, and the item reads `fn <name>`. Outside an open turn it raises `TurnClosed`.

## Attachments

An attachment carries a raw body, such as a file's contents, without quoting or escaping. It starts at column 1 after all the code:

```text
# goal: write report.txt from the attachment
($fs/write_text "report.txt" (attachment "report"))
(Outcome ^^done ^reply "Report written.")
<<<report END
Raw text, including "quotes" and \d.
END
```

- The header is exactly `<<<name TERMINATOR`, two words. The name matches `[A-Za-z0-9_.-]+` and is unique in the response. The terminator is any token without whitespace; the body ends at a line that equals it.
- `(attachment "report")` returns the body as a string. The body is kept byte for byte, including its trailing newline. An unknown name raises `unknown attachment report`.
- A header `<<<report` defaults to `END`. Write the terminator explicitly when the body contains a line equal to `END`. A closing marker is required in either form.
- A block starts only where the text before it reads as complete Gene forms, so `<<<` inside a string does not start one. Only blank lines may separate blocks.
- The code that reads an attachment comes before the block. Never put code after the first block, not even the final `(Outcome ...)`: the Outcome ends the code, and the blocks follow it.
- After the last attachment, one repeated terminator line is dropped, as are blank lines and comments. A second repeat fails with `stray END after the last block`; delete the extra line.
- Attachments exist for the turn that carries them. Write the body to a file if a later turn needs it.

> **Watch out:** history shows older attachments as `<<<name ELIDED` followed by `[elided N bytes; (recall "T.attachment.name")]`. That is a summary. Copying it into a new attachment fails with `attachment name is a history placeholder; use recall to recover its original body or provide the full attachment`. Call `(recall "T.attachment.name")` or write the full contents again.

## Apply a patch

An apply-patch block edits files without shell redirection. At most one block follows the code, and it applies before the code runs:

```text
(append_prompt "tests" ($os/exec "gene" "test"))
(Outcome ^prompt "Inspect the test result." ^reply "I patched the parser and ran the tests.")
*** Begin Patch
*** Update File: src/parser.gene
@@ (fn parse
-  (let depth 0)
+  (var depth 0)
*** Add File: notes/changes.txt
+parser counts depth
*** Delete File: old.txt
*** End Patch
```

| Line | Meaning |
| --- | --- |
| `*** Add File: path` | Create a file from `+` lines. It must not exist. |
| `*** Update File: path` | Edit a file with hunks. Optional next line `*** Move to: new/path`. |
| `*** Delete File: path` | Remove a file. No hunks. |
| `@@` or `@@ anchor` | Start a hunk. The anchor text must begin exactly one line of the file; the hunk is searched from there. |
| ` ` / `-` / `+` lines | Context, removed, added. An empty line is blank context. The first hunk may omit `@@`. |
| `*** End of File` | After a hunk: anchor it at the end of the file. |

Rules:

- Paths are relative to the workspace. An absolute path or one with a `..` segment fails with `invalid relative patch path P`.
- Context matches exactly, then ignoring trailing whitespace, then ignoring leading and trailing whitespace. Each must find one place: `context not found` and `context is ambiguous` name the file and hunk number.
- The Harness computes every new body before writing anything. A failed preflight writes nothing. A failed write restores the originals.
- The result is the first item of the next request: `[N.patch] applied: src/parser.gene +1 -1, notes/changes.txt +1 -0 (new), old.txt (deleted)`, `[N.patch] failed: ...`, or `[N.patch] partial: ...` when a restore also failed. **A failed patch skips the code**, and the turn counts as an error turn.
- A response that is only a patch block continues with the patch result as its prompt.
- CRLF files keep their line endings. File permissions and symlinks are kept.

> **Watch out:** `[N.patch] failed: a.txt hunk 1: context not found` means your `-` or context lines do not match the file as it is on disk. Read the file again and write the hunk from its current text. Edits from another session in the same workspace apply one after another, so a patch always prepares against the latest committed content.

## Ask questions

`^questions` pauses the round until the operator answers. Each question is a map:

```gene
(Outcome
  ^questions [{^id "db" ^prompt "Which database?" ^choices ["sqlite" "postgres"] ^recommended "sqlite"}
              {^id "tags" ^prompt "Which features?" ^choices ["auth" "api"] ^^multi}
              {^id "wipe" ^prompt "Delete the old data?" ^kind "confirm"}
              {^id "name" ^prompt "Project name?"}]
  ^reply "I need four decisions before I create the project.")
```

| Field | Rule |
| --- | --- |
| `^id` | Non-empty string, unique in the batch. |
| `^prompt` | Non-empty string. |
| `^choices` | Optional non-empty list. Without choices the answer is free text. |
| `^recommended` | Must be one of the choices; the operator sees it preselected but still answers. |
| `^^multi` | Several choices may be selected; the answer is a list. Must be a Bool. |
| `^kind` | `"confirm"` asks yes or no (choices become `true` and `false`). `"text"` and `"select"` are the defaults. Plugins add kinds. |
| `^view` | An optional card tree that replaces the default controls; see [Cards](cards.md). |

A batch holds 1 to 8 questions. The operator may answer some and skip others, or dismiss the batch. The next request carries `[N.answers]` with the answer map, where a skipped question reads `unanswered`:

```text
[58.answers]
#{^db "postgres" ^name unanswered ^tags ["auth"] ^wipe true}
```

Errors: `questions must be a batch of 1–8 items`, `a question requires a non-empty id and prompt`, `duplicate question db`, `question db recommended value is not a choice`, `question db requires choices`, `unknown question kind X`.

> **Why:** the answers resume the round with a new turn, so ask once with everything you need instead of asking in several rounds. How a batch is stored and recovered is in [Records and wire contracts](protocol.md).

## Recall an elided body

`(recall "id")` returns the full text of an item that the history shortened:

```gene
(let body (recall "57.tests"))
(append_prompt "tail" ($str/slice_bytes body 0 2000))
(Outcome ^prompt "Read the first part of the earlier test output." ^reply "I recalled the test output.")
```

- Ids are the item ids you saw: `57.tests` for an `append_prompt "tests"` item, `57.attachment.report` for an attachment you sent, `57.patch_body` for a patch you sent.
- A shortened item keeps its first and last 6 KiB and marks the cut with `… [elided N bytes at offset 6144; read them with (append_prompt "label" ($str/slice_bytes (recall "57.tests") 6144 12000)), at most about 12000 bytes per call] …`.
- Appending the whole recalled text does not help: an item over 16 KiB is shortened again. Slice the part you need, as the marker shows.
- Recall works across restarts. An unknown or expired id fails with `unknown or expired recall id 3.x`.

How and when history shortens content is in [Turns and rounds](turns.md#history-and-recall).

## Cards

`(card "id" ^title "Short title" tree)` shows an inline card in the conversation. `^state` with literal `(fn ...)` forms for `^view` and `^update` makes it interactive. The `^view` and `^update` values must be literal functions: `card ^view must be a literal (fn ...) form` is the error for anything else. Card trees, state and question views are in [Cards](cards.md). `card_update` and `card_state` change and read a card's state.

## Names bound in a response

Every response is evaluated in an environment with these names. The standard library is reachable through `$` (`$fs/...`, `$str/...`, `$os/...`). Relative paths resolve against the workspace root.

| Name | What it is |
| --- | --- |
| `Outcome` | The constructor for the last value. It also accepts the short spellings plugins declare. |
| `append_prompt` | Adds a labeled item to the next request (literal label required). |
| `attachment` | `(attachment "name")` reads a raw body from this response. |
| `recall` | `(recall "id")` returns the full body behind an elided item. |
| `workspace`, `manager`, `session` | The global objects. Read them by property path (`workspace/root`, `session/id`) without parentheses; see [Objects](objects.md). |
| `discover`, `doc` | `(discover "topic")` searches documentation and capabilities; `(doc "id")` loads a registered chapter or a page of this book and its reference; see [Discovery](discovery.md). |
| `card`, `card_update`, `card_state` | Cards, while the cards feature is active. |
| plugin functions | Every function an active plugin contributes, by name; see [Plugins](plugins.md). |

A name outside this list is undefined (`undefined symbol: println` for a bare `println`; write `($println value)`). Property paths are values: `(workspace/root)` fails with `cannot call workspace/root: value is Str, which is not callable`.

> **Why:** the response runs in a module that defines and imports nothing else, so a name you define, such as `h`, cannot collide with Harness internals.

Each response has a runaway limit (by default 600 seconds and 1024 MB, setting `response_budget`). Past it the turn fails with `response budget timed out`.

## Slips the reader tolerates

The reader is strict, and it tolerates exactly these slips, each of which removes only text that cannot be a form meant to run:

1. One Markdown fence around the whole response is removed.
2. After the last block, blank lines, comments, a closing fence, `EOF`, and a leaked markup tag such as `</tool_call>` are ignored.
3. One repeated terminator line after the last block is dropped; a second fails with `stray END after the last block`.
4. A response with no code at all is the final reply ([Plain text is a final reply](#plain-text-is-a-final-reply)).

Anything else, such as prose before the code, code after a block, or a fence around part of the response, is an error with a repair hint. A new tolerance is added to this list, not to a hint.

## Plain text is a final reply

A response with no code at all is taken as the final reply, `(Outcome ^^done ^reply text)`. The rule applies when the text contains none of `(Outcome`, `(append_prompt`, `*** Begin Patch` or `<<`, and no line starts with `(`, `` `( ``, `[`, `{` or `<<`, and either the reader rejects it or it reads as several bare words:

```text
Hi! I can answer that directly.
```

This ends the round with that sentence as the reply. A single non-symbol value stays code, so `42` or `"text"` continues rather than finishes.

> **Watch out:** the fallback is a safety net, not a style. A response such as `Done.` followed by a `(Outcome ...)` line is code mixed with prose and fails as `undefined symbol: Done.`

## Gene idioms for responses

Gene is not Lisp, Python or JavaScript, and the names a model reaches for from those languages are mostly absent. The table below is the Gene working sheet that every system prompt carries; it is generated from `src/builtin/gene_reference/sheet.gene`, and the test suite evaluates every row and checks that this table matches the sheet, so the result is what the code gives. When you need a list, map, text or number operation, copy a row instead of guessing a name, and search for anything else with `($docs/search "name")`.

| To | Write | Gives |
| --- | --- | --- |
| Choose between two values | `(if (> 2 1) "big" else "small")` | `"big"` |
| Without else a false if gives nil | `(if false "big" "small")` | `nil` |
| Choose among several | `(let n 0) (if (> n 0) "pos" elif (== n 0) "zero" else "neg")` | `"zero"` |
| Change a value | `(var n 1) (set n (+ n 1)) n` | `2` |
| Loop over a list | `(var total 0) (for x in [1 2 3] (set total (+ total x))) total` | `6` |
| Loop over numbers | `(var out []) (for i in ($range 0 3) (out .push i)) out` | `[0 1 2]` |
| Loop over a map's entries; keys are symbols, so $to_str them | `(var out []) (map_for [k v] in {^a 1} (out .push [($to_str k) v])) out` | `[["a" 1]]` |
| Define and call a function | `(fn area [w h] (* w h)) (area 2 3)` | `6` |
| Match a value | `(match 2 when 1 "one" when 2 "two" else "other")` | `"two"` |
| Logic | `[(&& true false) (\|\| false true) (! true)]` | `[false true false]` |
| Probe a call that may fail | `(try ($parse/parse_int "x") catch Throwable "failed")` | `"failed"` |
| Divide, remainder, modulo | `[(/ 7 2) (/ 7.0 2) (// 7 3) ($math/mod -30 360)]` | `[3 3.5 1 330]` |
| Round and convert numbers | `[($math/round 3.5) ($math/floor 3.7) ($to_int 2.7) ($to_float 3)]` | `[4.0 3.0 2 3.0]` |
| Round to two places | `(/ ($math/round (* 3.14159 100)) 100.0)` | `3.14` |
| Max, absolute value, clamp | `[($math/max 3 5) ($math/abs -2) ($math/clamp 300 0 255)]` | `[5 2 255]` |
| Text to a whole number | `[($parse/parse_int "12") ($parse/parse_int "ff" ^radix 16)]` | `[12 255]` |
| Number to text | `[($to_str 42) ($str/from_int 255 ^radix 16) ($str/pad_start "f" 2 "0")]` | `["42" "ff" "0f"]` |
| Decimal from text | `(let forms (($parse/read_all "1.5") -> $into [])) forms/0` | `1.5` |
| Split and join text | `[($str/split "a,b" ",") ($str/join ["a" "b"] "-")]` | `[["a" "b"] "a-b"]` |
| Build text | `(let t "x") [($to_str "n=" 1) $"v=${t}"]` | `["n=1" "v=x"]` |
| Change case, trim | `[($str/lower "Ab") ($str/upper "ab") ($str/trim " a ")]` | `["ab" "AB" "a"]` |
| Test text | `[($str/contains? "abc" "b") ($str/starts_with? "abc" "a") ($str/ends_with? "abc" "c")]` | `[true true true]` |
| Size of text | `[($size ($chars "héllo")) ($str/byte_size "héllo")]` | `[5 6]` |
| Slice text: end index, or bytes from a start | `[($str/slice "hello" 1 3) ($str/slice_bytes "hello" 1 3)]` | `["el" "ell"]` |
| Find and replace text | `[($str/index_of "abc" "c") ($str/index_of "abc" "z") ($str/replace "a-b-c" "-" "+")]` | `[2 nil "a+b+c"]` |
| Characters as text | `($graphemes "ab")` | `["a" "b"]` |
| Split on a pattern | `(#"[^a-z]+" .split "hi, there")` | `["hi" "there"]` |
| Replace with a pattern | `(#"-+" .replace_all "a--b-c" "+")` | `"a+b+c"` |
| Capture with a pattern; no match is nil | `(let m (#"id=([0-9]+)" .match "user id=42")) [m/groups/0 (#"q" .match "abc")]` | `["42" nil]` |
| Read list items | `(let xs [10 20 30]) (let i 2) [xs/0 (xs .get i) ($first xs) ($last xs) ($size xs)]` | `[10 30 10 30 3]` |
| Add to and join lists | `(let a [1]) (a .push 2) (let b [3]) [a... b...]` | `[1 2 3]` |
| Transform and keep items | `[($map [1 2] (fn [x] (* x 2))) ($filter [1 2 3] (fn [x] (> x 1)))]` | `[[2 4] [2 3]]` |
| Membership, first items | `[([1 2] .contains? 2) ($take [1 2 3] 2)]` | `[true [1 2]]` |
| Sort: returns a new list, bind it | `(let xs [3 1 2]) (let sorted ($order/sort xs)) [sorted xs]` | `[[1 2 3] [3 1 2]]` |
| Sort by a key, descending | `($order/sort_by [1 3 2] (fn [x] (- 0 x)))` | `[3 2 1]` |
| Sort by two keys with ^compare | `($order/sort [{^n "b" ^y 1} {^n "a" ^y 1} {^n "c" ^y 0}] ^compare (fn [p q] (if (!= p/y q/y) ($order/compare p/y q/y) else ($order/compare p/n q/n))))` | `[{^n "c" ^y 0} {^n "a" ^y 1} {^n "b" ^y 1}]` |
| Read map keys | `(let m {^a 1}) (let k "a") [m/a (m .get k) (m .get "b") (?? (m .get "b") 0)]` | `[1 1 nil 0]` |
| Count by key | `(let counts {}) (for w in ["a" "b" "a"] (counts .put w (+ 1 (?? (counts .get w) 0)))) counts` | `{^a 2 ^b 1}` |
| Keys, values, size | `(let m {^a 1 ^b 2}) [($map_keys m) ($map_values m) ($map_size m)]` | `[["a" "b"] [1 2] 2]` |
| A new map with one more key | `({^a 1} .assoc "b" 2)` | `{^a 1 ^b 2}` |

Rules that a table cannot show:

- `(if c a b)` is one arm of two forms, not a choice. Both run when `c` holds, and nothing runs when it does not. Write `(if c a else b)`.
- `let` binds a name once in a scope; binding it again fails with `duplicate binding: NAME`. Use `var` and `set` for a value that changes.
- `append_prompt` takes a string-literal label and exactly one value. Put several forms in `(do ...)`.
- Options are `^name value` or `^^flag` written in the call, as in `(register_plugin ^^replace "id" source)`. A map such as `{^^replace}` is one more positional argument, so `(register_plugin "id" source {^^replace})` fails with `expects 2..2 argument(s), got 3`.
- `elif` adds a condition to an `if`: `(if a x elif b y else z)`. Every `if` that must choose needs its `else`; do not nest ifs in the `else` arm.
- `$math/max` and `$math/min` take exactly two numbers. Three arguments fail.
- `($fs/write_text path text)` creates the directories above the file, so write `tests/a_spec.gene` directly. `($fs/make_dir path)` makes one with every missing level. There is no `$fs/mkdir`.
- Tests import `$test/[describe it]`, not a bare `describe`; see (doc "book/testing").
- `$size` counts lists and maps, not text. There is no `$parse/parse_float`, `$to_float` of text, `$str/length`, `$reduce` or `$sum`; use the rows above.
- A function written in the response is called with the arguments it declares: `(fn [a b] ...)` takes exactly two.
- Write source longer than a screenful as an attachment, then run `(check_source text)` on it before registering. It returns `{^ok true ^forms N}`, or `{^ok false ^message ^line ^context}` with the line of a stray or unclosed delimiter and the lines around it. Do not count parentheses by eye; see [Attachments](#attachments).

## Repair hints

When a turn fails, the next request carries `[N.error]` with the message, then a `[repair]` block when the Harness has a hint for that message. Each hint ends with `Read (doc "<id>").`, naming the section of this book that explains the rule. The first rule that matches wins:

Hints come in classes. Most are built from what the runtime and the docs actually hold rather than from a list of known mistakes, so a spelling no one has tried before still gets an answer:

| Failure | `[repair]` says |
| --- | --- |
| An unbound name, or `cannot call $ns/x` | What the runtime has: every namespace whose last segment matches (`$floor` is `$math/floor`, `println` is `$println`), the names the namespace really defines, or the closest namespaces and built-ins. Then where to search: `(discover "x" ^kind "functions")` and `($docs/search "x")`. |
| `no message 'x' on T` | The messages `T` accepts, read from the runtime. A message on nil says that a path named a key that is not there. |
| `F expects …` | `F`'s signature from the reference, and how to print the argument's type with `($head value)`. |
| Wrong number of arguments | Options are `^name value` or `^^flag`, never a map. |
| `cannot call X: value is T, which is not callable` | `X` is already a value: drop the parentheses (`m/groups/0`, not `(m/groups/0)`). Property paths such as `session/id` are values too. |
| A reader error | Return only forms and `#` comments. For an unbalanced form, the line and the closer to add (``add ')' before that ']'``); long source belongs in an attachment checked with `(check_source text)`. |
| A block-layout error | Where the line belongs: every form above the first block, one terminator per block, the header `<<<name END`. |
| A Harness contract | The rule that was broken: `append_prompt`'s literal label and one value, a continuing Outcome's prompt, positional Outcome values from an unescaped quote in `^reply`, recall ids, `View not found` before publication, a printed map passed to `$fs/list_dir`. |
| A Gene trap search cannot find | The language rule behind it: `%` is unquote (remainder `(// a b)`, modulo `($math/mod a b)`); a two-form `if` runs both forms; `let` binds once; `for` needs `in`; map keys are symbols, so sort them as text; text has no length (`($size ($chars text))`); there is no `reduce` or `sum`; `push` is a message; `and`, `or` and `nil?` are `&&`, `\|\|` and `$absent?`; an import names what it takes from a file; `$to_float` converts numbers, not text. |
| Raised inside code the response called | The response's own forms are not the problem, and no spelling is taught. |

> **Watch out:** a `catch` clause catches only its own branch. `(try expr catch Error ...)` does not catch a wrong type, an unbound name or division by zero, which are faults; `(try expr catch Fault ...)` does not catch an error such as the `ParseError` that `($parse/parse_int "ff")` raises. Probe with `(try expr catch Throwable "failed")`, which catches both. When the response contains `catch Error` and fails with a fault, or contains `catch Fault` and fails with an error, the hint adds this note.

Block errors name the response line, for example `response:5: expected an attachment or patch after response code, found: Generate the deliverable now.`, `response:9: code after the last block: (Outcome ^prompt "x")`, `response:9: stray END after the last block: each block is closed by exactly one END`, `response:2: unterminated attachment a`, `response:5: duplicate attachment a`, `response:6: a response may contain at most one patch`, `response:3: unterminated patch`, and `invalid attachment name or terminator`. A prose first line adds the sentence about stopping at the symbol shown earlier.

Three failed turns in a row stop the round ([Turns and rounds](turns.md#consecutive-errors)).
