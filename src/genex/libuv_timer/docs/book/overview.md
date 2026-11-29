# Overview

`genex/libuv_timer` is a reference timer for Gene's native ingress: a libuv
timer on its own thread delivers the bytes `tick` to a Gene handler every
10 ms. Use it as a pattern for owned native event sources.

Add the dependency to the consumer's `package.gene`, then import from the
library entry (module `timer`):

```gene
{^dependencies {^libuv_timer (dep "genex/libuv_timer" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import $io/[IoResource])
(import open ^from "." ^pkg "libuv_timer")
```

`timer/open` takes a handler function that receives each payload as bytes, and
returns a `timer/Timer`. The timer owns the native library and its ingress
subscription:

```gene
(let timer (open (fn [payload] ($println ($binary/to_str payload)))))
($sleep 50)
($println timer/.status)                       # {^state "active" ^received 4 ...}
(timer .IoResource:close)
(await (timer .IoResource:wait_closed))
```

Closing stops admission. Waiting for close finishes when libuv has run both
handle-close callbacks, the native thread has joined, in-flight entries are
done and the handler has returned. Cancelling the waiting task does not cancel
that retirement. After the wait, the status `state` is `"closed"` and the
native library is released.

## Limits

- The 10 ms interval is fixed (`native/timer.c`).
- The status map forwards the subscription's counters (`received`,
  `delivered`, `handled`, `rejected`, `discarded`, `queued_count`,
  `in_flight`) and its terminal state.
- Needs libuv >= 1.52.1, < 1.53 through pkg-config, on arm64-macosx or
  amd64-linux.
