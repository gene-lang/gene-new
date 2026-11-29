# Overview

`genex/tzdb` converts between instants and local times using compiled IANA
2026d zone rules shipped inside the package. It never reads the host
time-zone database.

Add the dependency to the consumer's `package.gene`, then import from the
library entry:

```gene
{^dependencies {^tzdb (dep "genex/tzdb" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import to_local resolve_local release_id ^from "." ^pkg "tzdb")
```

`tzdb/to_local` maps an instant into a zone:

```gene runnable
(import to_local ^from "." ^pkg "tzdb")
(var local (to_local 2024-07-01T12:00Z "America/New_York"))
local/datetime
# 2024-07-01T08:00:00-04:00[America/New_York]
```

`tzdb/resolve_local` maps a local DateTime and a zone to an instant. Both
return a map with `datetime`, `instant`, `offset_seconds`, `zone` and
`tzdb_release`. The clocks go back at 2024-11-03 01:30 in New York, so that
local time happens twice; `^fold` picks one:

```gene runnable
(import resolve_local ^from "." ^pkg "tzdb")
(var later (resolve_local ($datetime 2024 11 3 1 30) "America/New_York" ^fold "later"))
later/instant
# 2024-11-03T06:30:00Z
```

`tzdb/release_id` returns the release, `"2026d"`.

## Errors and limits

- An ambiguous local time raises `TimeError` ("ambiguous local time in zone")
  unless `^fold` is `"earlier"` or `"later"`. A nonexistent local time (the
  spring-forward gap, 2024-03-10 02:30 in New York) always raises `TimeError`.
- A zone name the package does not carry raises `PackageResourceError`.
- For historical offsets with seconds, `datetime` holds the exact local fields
  and `offset_seconds` keeps the interpretation, because a DateTime stores
  offsets to the minute.
