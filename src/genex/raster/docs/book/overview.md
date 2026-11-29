# Overview

`genex/raster` paints deterministically on the CPU by running a native C++
worker (Cairo path coverage, round pressure dabs, gradients, linear-sRGB
compositing, RGBA8 PNG output) in a fresh process per render. A render
takes a numeric request text and a staging directory you own.

Build the workers first (needs a C++17 compiler, pkg-config, Cairo, libpng and
zlib; set `SDKROOT` if the default SDK cannot link):

```
gene run src/genex/raster/tools/build.gene <output-directory>
```

This writes `raster-worker` (protocol 1, kept if present) and
`raster-worker-v2`. Point `GENE_RASTER_WORKER` and `GENE_RASTER_WORKER_V2` at
them, or place them in the package's `build/` directory.

Add the dependency to the consumer's `package.gene`, then import from the
library entry:

```gene
{^dependencies {^raster (dep "genex/raster" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import worker_profile worker_render decode_png ^from "." ^pkg "raster")
```

`raster/worker_profile` identifies the worker (`^version 2` picks the v2
executable; default 1) and `raster/worker_render` renders one request:

```gene
(let profile (worker_profile ^version 2))
(let stage "stage")                       # a private directory you create
($fs/make_dir stage)
(worker_render profile "2 4 4 1 0 0 1 0 0" stage)   # "4 4 0 0": width height dabs work
# stage now has observation.png, thumbnail.png, pixels.rgba and request.txt
```

The request is protocol 2: `2`, width, height, background RGBA, mask count,
layer count, then layers. `raster/decode_png` takes the profile, PNG bytes and
a staging directory and returns `{^width ^height ^pixels ^png}`, with `pixels`
as RGBA bytes:

```gene
(decode_png profile png_bytes stage ^timeout_ms 5000)
```

## Errors and limits

- `raster/RasterError` is raised for a missing worker, a changed worker binary
  (its digest is checked on every call), a request over 8 MiB, a PNG over
  16 MiB, a non-positive `^timeout_ms`, a failing worker and a timeout (the
  error's `timed_out` is true; `raster/worker_render` allows 25 s, `raster/decode_png`
  30 s by default).
- The profile records the worker digest and its library digests; a different
  platform or library needs a new certified profile, because byte-identical
  output across platforms is not promised.
- The caller removes the staging directory and its outputs.
