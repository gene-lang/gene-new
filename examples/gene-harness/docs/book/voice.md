# Voice

This chapter covers talking to a conversation and hearing it answer: how the operator turns voice on, what the model receives from a spoken prompt, how replies are spoken, how speech engines are chosen and configured, and how to add an engine from a plugin. After it you can configure a host recognizer or synthesizer, write replies that read well aloud, and know what audio is kept.

Voice is the built-in `voice` plugin. It adds a Voice button to the web client, holds the single speaker claim for the workspace, and contributes the `speech_recognizers` and `speech_synthesizers` rows that the host's speech service chooses from. The generic audio, PCM, and worker plumbing lives in the `audio` package.

## Turn voice on

Voice is off after every page load. The operator enables it for one conversation with the Voice button, then speaks:

| Mode | Gesture |
| --- | --- |
| Hold to talk | Hold the microphone button, or focus it and hold Space; release to send |
| Click to start / stop | Click once to start, once to stop |
| Hands-free | Needs a host recognizer; starts after sustained speech and finishes after silence |

Escape cancels a capture. Voice stays pinned to the conversation where it was enabled when the operator browses elsewhere. The microphone is requested at the first recording gesture, or when hands-free is selected.

Voice settings choose: send on release or review the recognized text first; speak replies; speak progress replies; browser or host engine for recognition and for speech; the browser voice and recognition language. Preferences and unsent voice drafts live in the tab's session storage.

Hands-free playback is **Half duplex** by default: recognition pauses while a reply plays, and holding the microphone or Space interrupts it. **Headphones** lets the operator interrupt by speaking, and should be chosen only when playback cannot feed back into the microphone.

> **Watch out:** the recovery UI (`/ui/default`) mounts no Voice contribution, and `GET /api/v9/voice/status` answers `Voice is off in the recovery UI.` there.

## Spoken prompts

A recognized utterance is sent as a literal user prompt, never as a slash command, even when the text starts with `/`. It carries input metadata `{^kind "voice" ^recognizer NAME ^audio_ms N}` (a recognizer name of at most 128 bytes and a duration from 0 to 86 400 000 ms; anything else fails with `Voice input needs a recognizer and an aggregate duration from 0 to 86400000 ms.`). A spoken prompt sends neither typed composer text nor attachments.

While the conversation is busy or waiting for answers, recognized text stays in a separate queued voice draft, and further captures append in order. A definite refusal leaves an unsent draft for review. An uncertain HTTP result keeps its original request identity under **Resolve voice submission**; disabling the plugin does not remove that control. If recognition fails or times out, the partial text is kept as a held draft that needs an explicit send.

Voice does not answer waiting question batches ([Operator input](operator_input.md)).

## What the model is told

While voice is enabled for a conversation, the plugin's `request/prepare` hook adds a short temporary note to each turn (header `[harness_voice]`):

- If the current round's input is a spoken prompt: it came from speech recognition and may contain recognition errors; read it charitably.
- If replies are being read aloud: when the final reply holds code, tables, lists, links, or paths, add `^audio_reply`.

Detailed guidance is in the `harness/voice` document.

## Write replies that sound right

Replies and progress replies are spoken. The host turns reply text into speech deterministically, without a model: it drops Markdown images, keeps link text, shortens URLs to their host, reads a small code span as its word and a larger one as "code", removes emoji, HTML, and list markers, says "Code on screen." for a fenced block and "Table on screen." for a table, and shortens long numbers ("a long number"), hashes ("a hash"), and paths to their last segment.

When a reply has material that reads badly aloud, give the spoken version yourself with `^audio_reply` on the final Outcome:

```gene
(Outcome ^done true
  ^reply "Here is the comparison:\n\n| plan | cost |\n| --- | --- |\n| A | 10 |\n| B | 14 |"
  ^audio_reply "Plan A is cheaper than plan B. The full table is on screen.")
```

`audio_reply` is one to three plain sentences of at most 2 KiB. It needs a non-empty `reply` alongside it. An invalid `audio_reply` is dropped with the warning `Ignored audio_reply: use at most 2 KiB of nonempty text alongside reply.` and the text reply still succeeds. When a reply has a fence or table and no `audio_reply`, a trace event `voice/audio_reply_missing` is recorded. The spoken text is stored with the reply; the audio is not.

A `speak` request names a stored reply by id (`SESSION/SEQ`), so a client can replay a historical reply: the host takes the spoken text from that reply's `audio_reply`, else from the normalized reply text. Starting a capture interrupts speech.

## Choose speech engines

Speech engines are rows in the `speech_recognizers` and `speech_synthesizers` registries. For each kind the speech service picks, in order:

1. the profile's `voice` map,
2. the environment variables `GENE_HARNESS_RECOGNIZER` / `GENE_HARNESS_SYNTHESIZER`,
3. the workspace `voice` setting,
4. the available row with the lowest `auto` rank (ties by name).

A named engine that is unavailable is not replaced by another one. Engines with no `auto` rank (the cloud synthesizer) are used only when selected by name. With no host engine available the operator keeps browser speech and typed input:

```text
No host recognizer is configured. Browser speech remains available.
Speech recognizer whisper_local is unavailable; check its installation and host configuration.
```

The `voice` setting is a map ([Settings](settings.md)):

```gene
^voice {^recognizer "whisper_local" ^synthesizer "piper"
        ^language "en" ^rate 1.0}
```

Other keys engines read: `voice` (a voice id), `model` (ElevenLabs), `context` (a whisper prompt), `speaker_id` (Piper). Credentials come only from the host environment, never from this map. `GET /api/v9/voice/status` (browser authentication) lists, per kind, the selected engine, its unavailable reason, and every engine row with its availability. Choose **Configured host engine** in Voice settings to use them; a missing model or service shows a notice and keeps typed input working.

## Built-in engines

| Engine | Kind | Set up |
| --- | --- | --- |
| `whisper_local` | recognizer | `GENE_WHISPER_URL` set to a warm loopback whisper.cpp `/inference` URL such as `http://127.0.0.1:52649/inference` |
| `piper` | synthesizer | `piper-tts` in a Python environment: `GENE_PIPER_PYTHON` = that Python, `GENE_PIPER_MODEL` = the `.onnx` voice |
| `macos` | recognizer and synthesizer | Build the helper, set `GENE_MAC_SPEECH_HELPER` to its path |
| `elevenlabs` | synthesizer | Select it explicitly; `ELEVENLABS_API_KEY` and `ELEVENLABS_VOICE_ID` (or `voice` in the map) |

`whisper_local` accepts only a loopback `http://127.0.0.1:` or `http://localhost:` URL, and sends one WAV in memory over multipart HTTP. Start whisper.cpp with its model loaded and without its ffmpeg conversion option, which writes a temporary file. `piper` keeps one warm helper process and exchanges framed PCM with Gene.

The `macos` engine needs macOS 26 and its Swift SDK. Build the helper from the repository root; it prints the executable path (`GENE_MAC_SPEECH_SDK` selects an SDK):

```text
gene run examples/gene-harness/src/audio/build_mac.gene
```

macOS recognition uses SpeechAnalyzer and its assets must already be installed with the helper's `--install LANGUAGE` command. `elevenlabs` streams `pcm_24000` over HTTPS.

## Add an engine from a plugin

A plugin contributes rows with `PluginHost:contribute`. A row supplies `name`, `available`, `open`, and `close`, plus one of `transcribe` (segmented recognition), `stream` (streaming recognition), or `synthesize` with a mono s16le `format` (synthesis). Set `^auto N` only when the engine should be picked without being named.

```gene
(host .PluginHost:contribute "speech_synthesizers"
  {^name "my_voice" ^summary "Example synthesizer" ^streaming false
   ^format {^rate 22050 ^channels 1 ^encoding "s16le"}
   ^available (fn [] (if (== ($os/env? "MY_VOICE_MODEL") nil) "Set MY_VOICE_MODEL." else nil))
   ^open (fn [settings] (open_my_engine settings))
   ^close (fn [resource] (close_my_engine resource))
   ^synthesize (fn [resource, text, settings, emit]
     (emit (synthesize_pcm resource text settings)))})
```

- `available` returns nil when ready, or a reason string that the status endpoint and the settings table show.
- The kernel owns what `open` returns and closes it when the activation retires or the selection changes. Keep `close` safe for a resource whose operation failed halfway. `open` has a 15 s bound, so keep persistent readers out of it: return `dispatch_message` and `dispatch_error` callbacks and the service starts the reader for a framed worker.
- A non-streaming `synthesize` completes one short text segment before the service applies playback backpressure; do not hold a shared engine lock across a call that can wait on playback credit. A streaming engine's `emit` can suspend on credit. `^^drain_on_cancel` lets an in-flight segment finish reading when playback is cancelled.
- The output must be mono s16le PCM; otherwise: `Speech engines must emit mono s16le PCM.` One response is at most 16 MiB (`A speech response exceeds 16 MiB.`).

## Voice frames and credit

The host speaks to the browser over a same-origin WebSocket at `/api/v9/voice` (subprotocol `gene-harness-voice.1`), separate from the event stream. Control messages are JSON text of at most 64 KiB: `hello` (with the page's CSRF value and client id), `claim`, `capture/start`, `capture/end`, `capture/cancel`, `speak`, `speak/cancel`, `player`, and `latency`. Audio is binary frames:

| Part | Size |
| --- | --- |
| Kind | 1 byte: `1` microphone, `2` playback |
| Stream | 4 bytes, little endian, from 1 |
| Sequence | 4 bytes, little endian |
| PCM | complete s16le samples, at most 64 KiB |

Microphone frames are 16 kHz mono and at most 640 bytes (20 ms); sequence numbers must run without gaps, and an utterance may hold at most 120 seconds of audio (`An utterance may contain at most 120 seconds of audio.`). A socket may have at most four open utterances and two active speaks, and cannot reuse a stream id (`Capture stream ids cannot be reused on this socket.`).

Playback is paced by credit: the host may have at most two seconds of PCM in flight. The browser reports `player` messages with the absolute bytes it has actually played; the host charges sent bytes until then, so a paused player stops credit (`PCM exceeds the player's two-second credit.`). A queued, prefetched reply sends `waiting` heartbeats with zero bytes, which keeps it alive without granting credit, while an active player that makes no progress for 30 seconds is stopped.

## One speaker per workspace

The microphone and speaker belong to one page at a time. `POST /api/v9/sessions/ID/voice` with `client_id`, optional `output`, and `enabled` claims or releases voice for a conversation and returns the claim; the most recently enabled page owns the speaker. A claim carries a private token for its page, while status and event broadcasts carry only a public revision so other pages see the change. A page that lost the claim gets `Another page owns voice. Enable voice explicitly to take it back.` and must enable voice again. A claim expires 10 seconds after its page's connections drop. Disabling or replacing the plugin resets an unused claim.

## Privacy and limits

- The browser's own speech recognizer may send microphone audio to its vendor and may need a network. Typed input always remains.
- Host engines receive audio or text only when selected. Microphone PCM and synthesized PCM stay in bounded memory: neither is an event, a media attachment, or stored. Durable data is the recognized prompt text, the input metadata, and the optional spoken reply text; timing summaries are ignorable trace events.
- Synthesized speech is cached in memory (at most 16 responses and 8 MiB) so a repeated line plays again without synthesizing.
- Engine calls are bounded and optional: an engine failure shows a notice and never fails a round.
