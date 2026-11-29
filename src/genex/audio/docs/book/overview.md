# Overview

`genex/audio` converts 16-bit PCM to and from WAV in memory, and frames
binary packets over a subprocess's pipes. It opens no audio device.

Add the dependency to the consumer's `package.gene`, then import from the
library entry (`audio` module) or from the `worker` module:

```gene
{^dependencies {^audio (dep "genex/audio" "0.1.0" ^path "<relative path to the package>")}}
```

```gene
(import wav_encode wav_decode pcm_duration_ms ^from "." ^pkg "audio")
(import open_worker close_worker ^from "./worker" ^pkg "audio")
```

`audio/wav_encode` wraps PCM bytes in a WAV; `audio/wav_decode` returns
`{^format ^pcm}`; `audio/pcm_duration_ms` gives the duration rounded down:

```gene runnable
(import wav_encode wav_decode pcm_duration_ms ^from "." ^pkg "audio")
(var pcm ($binary/from_list [0 0 1 0 2 0 3 0 4 0 5 0 6 0 7 0]))
(var wav (wav_encode pcm 8000))
(var back (wav_decode wav))
[($binary/size wav) (pcm_duration_ms pcm 8000) back/format (== back/pcm pcm)]
# [60 1 {^rate 8000 ^channels 1 ^encoding "s16le"} true]
```

## Worker packets

`worker/open_worker` starts a command and returns a map with `reader`,
`writer`, `task`, `gate` and `closed`. `worker/write_packet` and
`worker/read_packet` move one length-prefixed (u32) packet each, whatever the
short reads and writes; `worker/write_json` and `worker/read_json` do the same
for a JSON value. `worker/close_worker` closes both pipes, cancels and joins
the process, and waits for the pipes to finish closing. Run inside a task:

```gene
(import open_worker write_packet read_packet close_worker ^from "./worker" ^pkg "audio")
(let w (open_worker "cat" []))
(write_packet w/writer ($binary/from_list [1 2 3]))
(read_packet w/reader)  # #B16#010203
(close_worker w)
```

## Limits and errors

- Only 16-bit integer PCM, mono or stereo, 8000–192000 Hz; at most 64 MiB of
  PCM. Anything else raises `audio/AudioError`, as do a malformed RIFF
  container, a PCM length that ends inside a sample frame, a packet over
  `^max_bytes` (default 65536), and a pipe that closes inside a frame.
- `audio/wav_decode` skips unknown chunks and checks lengths, padding, block
  alignment and byte rate.
- The worker's stdout carries only framed data; diagnostics belong on stderr.
