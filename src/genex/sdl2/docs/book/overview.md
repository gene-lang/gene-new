# Overview

`genex/sdl2` opens SDL2 windows and OpenGL contexts from Gene and draws
through a small renderer (meshes, textures, text, input events, queued
audio). The bindings are compiled from `src/native.gene` into a shared
library that Gene loads at run time.

Build the library first (C compiler, Nim, pkg-config, SDL2 >= 2.0.18 and
SDL2_ttf >= 2.0.18; macOS and Linux). From the repository root:

```
python3 src/genex/sdl2/tools/build.py
```

It writes `src/genex/sdl2/build/libgene_sdl2.dylib` (`.so` on Linux).

Add the dependency to the consumer's `package.gene`, then import the
constants and `sdl2/load` from the library entry, and the packing helpers
from `buffers`:

```gene
{^dependencies {^sdl2 (dep "genex/sdl2" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import load init_video window_opengl window_hidden window_centered ^from "." ^pkg "sdl2")
(import f32_bytes u32_bytes ^from "./buffers" ^pkg "sdl2")
```

`sdl2/load` takes the library path and returns the bound functions of the
`native` module. A window, run on the application thread:

```gene
(var sdl (load "src/genex/sdl2/build/libgene_sdl2.dylib"))
(sdl/set_main_ready)
($assert (== (sdl/init init_video) 0) (sdl/error))
(var window (sdl/create_window "demo" window_centered window_centered 64 64
              (+ window_opengl window_hidden)))
(try
  # ... gl_create_context, device_new, draw ...
  ensure ($C/close window))
(sdl/quit)
```

`native/init`, `native/create_window` and the other integer-returning calls
give a negative value (or a null pointer) on failure; `native/error` returns
SDL's message. Windows, contexts and devices (from `native/device_new`) are owned pointers: close them
with `$C/close` in `ensure`, the device before its window, windows before
`native/quit`. Closing a device frees its meshes, textures and fonts; a freed
mesh id is rejected.

`buffers/f32_bytes` and `buffers/u32_bytes` pack a portable `(Buffer F32)` or
`(Buffer U32)` into the little-endian byte buffer the native calls take:
`1.0` becomes `[0 0 128 63]`.

## Limits

- The renderer needs OpenGL 3.3 core or newer; GL functions resolve through
  SDL at run time. Set the context attributes before creating the window.
- Call everything from the application thread.
