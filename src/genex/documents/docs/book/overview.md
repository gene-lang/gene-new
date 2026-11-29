# Overview

`genex/documents` identifies uploaded files (PNG, JPEG, WebP, PDF, DOCX,
UTF-8 text) and extracts text and page images from PDF and DOCX. It never
evaluates a document as Gene code.

Add the dependency to the consumer's `package.gene`, then import from the
library entry (`documents`) or from another module:

```gene
{^dependencies {^documents (dep "genex/documents" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import inspect_bytes ^from "." ^pkg "documents")
(import extract_document extract_pdf_page ^from "./extract" ^pkg "documents")
(import inspect_png ^from "./png" ^pkg "documents")
```

`documents/inspect_bytes` takes a file name and its bytes and returns the
display name, MIME type, kind and size:

```gene
(inspect_bytes "notes/a.md" ($binary/from_str "# hi"))
# {^name "a.md" ^mime "text/plain" ^kind "text" ^size 4}
```

For a PNG it adds `width`, `height`, `bit_depth`, `color_type`, `has_alpha`,
`animated` and `has_transparent_pixels` (always `nil`: the header says nothing
about pixels). `png/inspect_png` does that PNG check alone.

`extract/extract_document` takes a scratch directory, a name and bytes. For a
PDF it returns `{^text ^pages ^page_count ^text_pages ^truncated}`, where
`pages` holds `{^page ^mime ^data}` PNG renderings of the first `^preview_pages`
pages (0–4, default 2); for a DOCX, text only. `extract/extract_pdf_page`
renders one explicit 1-based page.

```gene
(let doc (extract_document "scratch" "report.pdf" ($fs/read_bytes "report.pdf")))
doc/text   # "Hello PDF\n\f"
```

## Errors and limits

- Failures raise `documents/DocumentError`: an unsupported type, non-UTF-8 or
  NUL-bearing text, a corrupt or encrypted file, a missing converter, a page
  out of range, or a timeout (20 s per process). A bad PNG also raises it.
- Input is at most 10 MiB; extracted text 128 KiB; rendered long edge 1600 px.
- PDF needs Poppler (`pdfinfo`, `pdftotext`, `pdftoppm`); DOCX needs macOS
  `textutil` and `unzip`. Converters get argument arrays, never a shell, but
  run as the host user; sandbox them for hostile input.
- Inspection identifies a format; it does not prove it decodes.
