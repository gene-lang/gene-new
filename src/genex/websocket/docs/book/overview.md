# Overview

`genex/websocket` is a polling WebSocket client (`ws://` and `wss://`) on top
of libcurl's WebSocket support. It keeps TLS verification on, validates the
upgrade, reassembles fragments and queues outbound messages. It never calls
Gene code from a native thread.

Build the native library first (C compiler, Nim, pkg-config, libcurl >= 8.11
with WebSocket support; on macOS use Homebrew curl):

```
PKG_CONFIG_PATH=/opt/homebrew/opt/curl/lib/pkgconfig bin/gene run src/genex/websocket/tools/build.gene
```

It writes `src/genex/websocket/build/libgene_websocket.dylib` (`.so` on
Linux). Add the dependency to the consumer's `package.gene`, then import from
the library entry:

```gene
{^dependencies {^websocket (dep "genex/websocket" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import load open send_text receive_text flush ^from "." ^pkg "websocket")
```

`websocket/load` takes the library path and returns the native binding that
every other call takes first. `websocket/open` connects and returns an owned
socket, polling cooperatively until the handshake completes. Each call below
takes the binding and the socket; close the socket with `$C/close` in `ensure`:

```gene
(let native (load "src/genex/websocket/build/libgene_websocket.dylib"))
(let socket (open native "ws://127.0.0.1:8080/" ^timeout_ms 2000))
(try
  (send_text native socket "hi")
  (var reply (receive_text native socket))     # nil until a whole message arrives
  (while (== reply nil) ($sleep 5) (set reply (receive_text native socket)))
  reply
  ensure ($C/close socket))
```

`websocket/send_text` queues a text message; `websocket/flush` pushes queued
writes and returns true once libcurl has taken them all (not a peer
acknowledgment). `websocket/receive_text` returns a string, with `""` for an
empty message. `websocket/send` and `websocket/receive` carry binary messages
as `(Buffer U8)`. Polling `websocket/receive` also advances writes.

## Errors and limits

- Every failure raises `websocket/WebSocketError`: a refused connection, a bad
  handshake, a handshake timeout (`^timeout_ms`, default 5000), an out-of-range
  limit, a binary message where text was expected, invalid UTF-8.
- `websocket/open` also takes `^protocol`, `^ca_file`, `^max_message_bytes` (default and
  maximum 16 MiB) and `^max_queued_bytes` (default and maximum 8 MiB).
- Proxy settings and redirects are not followed. A socket belongs to its
  creating thread. Close is best-effort and may drop queued messages.
