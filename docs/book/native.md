# Native code, builds, and deployment

This chapter builds and installs applications, calls C libraries, and runs
code you do not trust.

## Building a package

`gene build` builds a target that a package's manifest declares, such as an
application:

```sh
gene build hello
# Built acme/hello:hello -> .gene/build/dev/…/gene_application-hello
gene build --all --profile release --jobs 4
```

- The build snapshots the package's sources and reuses earlier artifacts
  when nothing they depend on has changed.
- `--locked` keeps the resolved dependency graph, `--offline` never fetches
  missing sources, and `--explain` says why each step ran or was reused.
- `gene run --snapshot file.gene` runs a package from the same captured
  sources instead of the files being edited, and records what ran. When
  `file.gene` is a declared application's entry, the compiled bundle is built
  once and reused by later starts; any other entry compiles from the captured
  sources each time.

## Installing an application

On macOS and Linux, a locked application can be installed under a prefix,
with a launcher in its `bin/`:

```sh
gene pkg resolve
gene install hello --prefix "$HOME/.local" --package-root .
"$HOME/.local/bin/hello"
gene uninstall acme/hello:hello --prefix "$HOME/.local"
```

`gene install` uses the lock offline and checks that the copy builds before
switching the launcher to it. An update keeps the earlier copy, and a running
program keeps its own copy until it exits, so uninstalling never pulls code
out from under it. The installed program no longer needs the source checkout.

## Calling C libraries

`$ffi/open` loads a shared library, and `$ffi/bind` binds one of its
functions with its C parameter and result types:

```gene
(let libc ($ffi/open "/usr/lib/libSystem.B.dylib"))
(let abs ($ffi/bind libc "abs" [C/Int] C/Int))
(abs -5)
# 5
```

The `C/…` types (`C/Int`, `C/Double`, `C/CStr`, `C/Ptr`, and the rest)
describe the C signature, and arguments are checked against them on each
call. A module can also declare bindings with `ffi/fn` and name a C struct
with `ffi/struct`:

```gene
(ffi/struct sqlite3_stmt ^fields [])
(type Stmt ^native {^abi sqlite3_stmt ^lifecycle manual})

(ffi/fn sqlite3_step
  ^library libsqlite3
  ^symbol "sqlite3_step"
  [stmt : Stmt] : C/Int)
```

A native type can own messages that point at native functions. `^native`
names a function whose first parameter is the receiver; the message lists the
remaining parameters and the result, and takes no body:

```gene
(ffi/fn sqlite3_column_count
  ^library libsqlite3 ^symbol "sqlite3_column_count"
  [stmt : Stmt] : C/Int)
(type Stmt ^native {^abi sqlite3_stmt ^lifecycle manual}
  (message column_count [] : I64 ^native sqlite3_column_count))

(fn width [stmt : Stmt] : I64 (stmt .column_count))
```

`(stmt .column_count)` in typed-native code lowers to a direct C call. Declare
the function before the type, and give the message a result type; a function
that does not accept the receiver, or whose other parameters or result differ
from the message, fails when the type is declared. A send is only lowered when
no type with a parent declares a message of the same name.

A package can build its own C sources with a `c_library` recipe in its
manifest, and load the result with `$pkg/native_binary` or
`$pkg/native_module`. `gene compile --target c` compiles a typed subset of
Gene to C. It is experimental, and [the native
example](../../examples/native/README.md) shows the whole workflow.

On macOS, if the default SDK cannot link, Gene tries the other installed SDKs,
newest first, and exports the first that links as `SDKROOT` before it plans a
native build. Finding it takes a trial link per SDK, so the choice is kept in
`~/.gene/c-sdk-selection.json` and reused until the compiler, the selected
developer directory, or the contents of the SDK directory change. Set
`SDKROOT` yourself to choose an SDK; Gene never probes or overrides it.

> **Watch out:** native code runs in your process with your permissions.
> Loading a library is trusting it; nothing in Gene can sandbox native code.

## Exchanging numeric buffers

Use `$binary/pack_le` to copy a packed numeric buffer into immutable
little-endian bytes. `$binary/unpack_le` takes the destination element type
and copies those bytes into a new buffer. Neither operation makes a List.

```gene runnable
(let samples ($buffer F32 [1.0 -2.5]))
(let raw ($binary/pack_le samples))
(let octets ($binary/unpack_le C/UInt8 raw))
(let restored ($binary/unpack_le F32 raw))
[octets/.to_list restored/.to_list]
# [[0 0 128 63 0 0 32 192] [1.0 -2.5]]
```

The type determines the width. Use fixed-width integer or floating-point
types such as `U16` or `F32`. A partial element raises `DecodeError`.
The bytes contain no type or shape information. Agree on both with the
native library. Ordinary `Buffer/to_bytes` remains specific to `U8`.

For a C function taking a mutable byte pointer and a `size_t` byte count,
bind one `(Buffer C/UInt8)` parameter and pass `octets`. Gene copies the
bytes into temporary storage and writes changes back when the call returns.
To read the changed values, pack `octets` again and unpack the result as
`F32`. The original `samples` and `raw` stay unchanged. The pointer expires
when the native call returns. Copy any data needed by a later GPU operation
into storage the native library owns before returning.

## Running code you do not trust

`gene run` and `gene eval` run with the permissions of the user who starts
them, and Gene has no ambient permission system. Code that can name `$fs` or
`$os` can use them, and an `Env` or a namespace filter does not change that.

The sandbox loader is what limits untrusted code. It loads a module from a
directory, and grants it only the effectful namespaces you list:

```gene
(let plugin ($runtime/load_sandboxed "plugins/greeter" "main.gene" [] []))
(plugin/shout "hi")
# "HI"
(plugin/peek)
# fails: cannot call $fs/read_text: gene/fs is not defined here
```

- The third argument lists granted namespaces, such as `["fs" "net"]`. Pure
  libraries, such as `$str` and `$json`, are always available.
- The fourth argument lists modules the plugin may share with the host.
  Nothing else outside its directory is reachable.

To bound memory and time as well, bind the call with an execution policy:

```gene
(let invoke
  ($runtime/bind_call plugin/handle [request]
    ^policy {^max_memory_mb 64 ^timeout_ms 2000}))
(invoke)
```

Running past either limit raises a `LimitExceeded` in the caller.
