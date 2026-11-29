# Overview

`genex/archive` checks and extracts ZIP files and wraps byte streams in gzip,
through a native C codec. It is not buildable without zlib (>= 1.2.11) and
utf8proc (>= 3.1.0) as system libraries, on arm64-macosx or amd64-linux.

Add the dependency to the consumer's `package.gene`, then import from the
library entry:

```gene
{^dependencies {^archive (dep "genex/archive" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import inspect_zip extract_zip_sync extract_zip ^from "." ^pkg "archive")
```

`archive/inspect_zip` takes a path and returns the number of accepted entries.
It reads only metadata; it does not check checksums and creates nothing:

```gene
(inspect_zip "assets.zip")  # the entry count, for example 12
```

`archive/extract_zip_sync` takes an archive path and a destination path that
does not exist yet, and returns the extracted entry count. It blocks its lane
until done. Services should use `archive/extract_zip`, which takes the same
arguments and returns a task you can await or cancel:

```gene
(let count (await (extract_zip "assets.zip" "out/assets")))
```

Extraction writes to a private sibling directory, verifies sizes and CRC32,
then renames it into place; on failure the staging directory is removed. The
destination must sit under a parent path with no symlinks. If cancellation
arrives after the rename, the finished destination and its count win.

## Errors and limits

- All three raise `archive/ArchiveError` for an unsafe, unsupported or corrupt archive:
  links, devices, encryption, ZIP64, duplicate or Unicode-colliding paths,
  overlapping records, and oversized declared sizes.
- Supported methods are store and deflate; paths must be UTF-8.
- `archive/gzip_reader` and `archive/gzip_writer` wrap an `AsyncReader` or
  `AsyncWriter`; the reader accepts several gzip members and checks the stream
  end.
