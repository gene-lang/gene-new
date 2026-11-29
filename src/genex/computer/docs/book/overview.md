# Overview

`genex/computer` drives a desktop or browser window through Cua Driver
0.34.0's command line. The host grants a target to an owner; the agent sees
only opaque IDs, observes, and acts on what it observed.

Add the dependency to the consumer's `package.gene`, then import from the
library entry:

```gene
{^dependencies {^computer (dep "genex/computer" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import open_driver grant_window observe action close_session ^from "." ^pkg "computer")
```

`computer/open_driver` takes a private state directory and connects to a
daemon the operator started. `computer/grant_window` is a host operation:
never expose it to a model. One observe-then-act round:

```gene
(let driver (open_driver "state/computer" ^socket "/path/to/daemon.sock"))
(let target (grant_window driver "agent1" 4321 17))   # pid, window id
(let seen (observe driver "agent1" target/id))
(action driver "agent1" target/id seen/observation "click" {^x 10 ^y 20} "req-1")
(close_session driver "agent1")
```

`computer/observe` returns `{^observation ^target ^result}`; `result` holds
content, including the screenshot as an image block, and `structuredContent`.
`computer/action` names `click`, `type`, `key` or `scroll` for a native window,
takes parameters as a map, and returns a receipt whose `state` is
`"completed"`, `"failed"` or `"unknown"`. Every `computer/action` consumes its
observation, so observe again before the next one. `completed` means the
driver returned, not that the effect happened. Replaying a request ID returns
its receipt; `computer/action_receipt` reads it back, also after a restart.
`computer/grant_browser` binds one active browser tab; its actions are
`click`, `type`, `navigate` and `scroll`. `computer/close_session` revokes the
owner's grants and releases the driver session.

## Errors and limits

- Failures raise `computer/ComputerError` with a `code`: `invalid_request`,
  `transport`, `capture`, `binding`, `not_found` or `cleanup`.
- A driver call times out after 30 s; its output is capped at 16 MiB and a
  request at 128 KiB. Request IDs are 1–128 bytes.
- `computer/open_driver` accepts `^transport`, a function `(tool args)` that replaces
  the subprocess, for tests without a driver.
- The package is an application-level scope boundary, not a sandbox.
