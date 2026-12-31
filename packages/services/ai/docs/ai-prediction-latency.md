<!-- packages/services/ai/docs/ai-prediction-latency.md -->

# AI prediction latency and multi-token prediction (MTPLX)

The question: does multi-token-prediction (MTP) speculative decoding, as
shipped by [MTPLX](https://pypi.org/project/mtplx/), make ErgoptiPlus's
while-typing prediction meaningfully faster? Where does the time go today,
and what should change whatever the backend?

The measuring tool is [tools/bench/ai-keystroke](../../../../tools/bench/ai-keystroke/README.md).
Its suite runs on the maintainer's Mac and produces the numbers this
verdict depends on. **No Apple Silicon measurement exists yet.** Every
statement below says whether it comes from the code (with a file), from a
measurement, from a vendor's own claim, or is an expectation still to be
measured.

## 1. The pipeline today (from the code, 2026-12-07)

### Trigger

All three drivers follow one plan, `packages/services/ai/src/common/engine/request_plan/debounce.lua`
(the Windows twin is `packages/services/ai/src/windows/engine/api/request_plan.ahk`). Since
2026-12-07 an automatic prediction fires only at a word boundary:

- The text must end at a word boundary (`ends_at_word_boundary`: whitespace,
  punctuation, a closing bracket or guillemet, the ellipsis or a no-break
  space after a word). The shared `word_boundary` vectors pin the list.
- A completed word fires at once with `llm_instant_on_word_end = true` (the
  default), else after `llm_debounce_ms`, now the wait after a word.
- A keystroke inside a word arms nothing and withdraws the pending timer:
  there is no mid-word pause trigger any more.
- Live mode (`live.json`) predicts at every word instead of every letter.
- A hotstring preview's expiry (Linux) and the hotstring chain (Windows,
  macOS) ask again only at a word boundary.
- Automatic sends are at least 300 ms apart (`llm_min_request_interval_ms`).
  An explicit request is never held, and an explicit trigger is not gated by
  the word.

### Cancellation

Every keystroke dismisses the prediction and kills the request in flight:

- macOS: `reset()` calls `cancel_streaming`, which terminates the curl
  `hs.task` (`packages/services/ai/src/macos/engine/prediction/engine.lua`).
- Windows: `LLM_Engine_CancelInflight` kills the curl child off the keystroke
  thread (`packages/services/ai/src/windows/engine/prediction/keystats.ahk`, `api/common.ahk`).
- Linux: `dismiss()` kills the curl process group
  (`linux/core/network/adapters/curl_http_client.lua`).

Whether the server stops generating when the client disconnects is a
property of the server, not of the app:

- Ollama and llama.cpp are expected to stop. This is unverified per version.
  The replay phase measures it: a server that keeps going delays the next
  trigger's time to first token (TTFT).
- Killing the curl that holds the stream is the cancel every driver has, and
  it is enough for a server that honors the disconnect. Since 2026-12-07
  `tools/test/test-ai-keystroke-bench.cjs` replays it on the mock's
  `/api/chat` with each driver's kill (the process group on POSIX,
  TerminateProcess on Windows): the server sees every candidate go, decodes
  nothing afterwards, and the next trigger is served at once. The same test
  with a server that keeps decoding (`abortOnDisconnect: false`, the
  `mlx_lm.server` behavior) wastes the whole budget and queues the next
  trigger behind it, so the check can fail.
- `mlx_lm.server` serves one request at a time. A comment in the macOS engine
  says an unreleased stream blocks the next prediction there.

### Request

The default profile is `basic`, with `max_words = 15`, so
`max_tokens = 100`. The context is the last 500 characters.

- Since 2026-12-07 every driver sends the same shape, the one of the shared
  `prompt_builder_core.build_messages` (vectors in
  `packages/services/ai/tests/common/unit/prompt_messages_vectors.json`): the template,
  with an empty `{context}`, is the system message and the typed text is the
  user message, **last**. The `basic` template also ends with
  `User context: {context}`, so a path that substitutes it in place keeps the
  text last too. A reasoning model is switched off by the request's `think`
  field alone, with no prompt suffix (since 2026-12-12 on Windows too).
- Before, Windows sent the whole template with the context substituted **in
  the middle**, as one user message (Ollama), or as the system message
  (remote). macOS and Linux already sent the context as the user message.
- macOS's default backend is MLX (`manifest.toml`: `hs = "mlx"`, model
  gemma-4-E2B-it). That path sends no template at all: it sends the bare last
  240 code points to `/v1/completions` (`packages/services/ai/src/macos/engine/api/mlx_inference.lua`).
- Windows and Linux default to Ollama with Qwen3.5-0.8B.
- Ollama requests use `/api/chat` with `think: false` and
  `keep_alive: "30m"`, and no `context` array.

KV reuse between keystrokes is left entirely to the server's prompt cache.
With the text last, two consecutive triggers share every token up to the old
text, so only the new words are prefilled again.

### Candidates

There are 3 candidates by default. Until 2026-12-07 every driver produced
them with **3 sequential requests**, each starting after the previous one
completed. Since then the plan (`packages/services/ai/src/common/engine/request_plan/batching.lua`)
also takes the backend: `concurrent` is true for a backend listed in
`packages/services/ai/catalog/common/inference.json` `candidates.concurrent_backends`, today
Ollama only, and every driver then sends the three requests **at once**:

- each candidate keeps its own temperature of the shared ladder, streams into
  its own row (the first to stream shows first), and a failed one is retried
  alone within the 2×3 attempt budget;
- Ollama queues them on its parallel slots (`OLLAMA_NUM_PARALLEL`), where they
  share the cached prompt prefix; a one-slot server simply serves them in
  turn, as before;
- every cancel kills each candidate's curl.

Ollama ignores `n` (measured), so no backend uses it, and top-k branching
needs `logprobs` on a path the drivers do not use. MLX (`mlx_lm.server`
answers one connection at a time), remote providers (billed and rate-limited
per call) and `llm.generation.sequential_mode` keep one request after
another.

Since 2026-12-07 every driver sends one temperature ladder, from one
source of truth: `packages/services/ai/src/common/engine/policy/temperature.lua` `candidate()`,
from the user's own temperature, with the steps of
`packages/services/ai/catalog/common/inference.json`, pinned by
`packages/services/ai/tests/common/unit/candidate_temperature_vectors.json`. The default
0.1 gives 0.10 / 0.44 / 0.68 everywhere. Before, the drivers differed for the
same settings:

| Driver  | Temperatures before                                                                               |
| ------- | ------------------------------------------------------------------------------------------------- |
| Windows | 0.30 / 0.48 / 0.66 (the raised base, then the shared 0.18 step)                                   |
| Linux   | 0.10 / 0.44 / 0.68 (the user's base)                                                              |
| macOS   | 0.30 / 0.60 / 0.90 (an explicit 0.30 step, in `api/ollama.lua`, `mlx_fetch.lua` and `remote.lua`) |

### Partial words

There is no token healing. The shared parser puts a space before the output
when the context ends inside a word (`packages/services/ai/src/common/engine/api/parser_core.lua`).
A mid-word trigger therefore gets next-word predictions glued after an
unfinished word. Only the `advanced` profile's `TAIL_CORRECTED` line can
complete the current word.

### Budgets

The Linux and Windows budgets are `llm_local_request_ms = 2000` and
`prediction_display_ms = 2000`. `constants.toml` records a measured p50 of
1573 ms for the display.

## 2. Where the time goes

One trigger costs:

```
TTFT (queue + prefill of the uncached suffix)
+ (tokens − 1) / decode rate
```

repeated 3 times in sequence, and the last candidate arrives at the sum of
the three.

Line stops (`\n`) and the word limit end most answers well before
`max_tokens`. A 5 to 15 word French continuation is about 8 to 30 tokens.
This is an expectation; the sweep reports the real count per length.

For a 0.8B to 4B model on Apple Silicon, prefill of a mostly cached prompt
should take tens of milliseconds, and decode of 10 to 30 tokens 100 to
400 ms per candidate. This is an expectation, not a measurement.
**Decode, multiplied by three sequential candidates, is expected to
dominate.** The sweep's `single` against `sequential` rows and its TTFT
column test this.

MTP speeds up decode only:

- It adds no prefill speed, so TTFT stays the same or gets slightly worse
  (draft heads, verification).
- It does nothing for queueing behind a stale request that the server failed
  to abort.
- Its gain falls when a batch is already decoding several sequences, because
  drafting trades spare compute in a memory-bound step, and batching spends
  that same slack.

### Measured so far: Ollama 0.33.3, Windows, CPU only (2026-12-07)

This was a smoke run of the suite on the developer PC: a Ryzen 5 3500U with
7 GB of RAM, under 1 GB of it free, running qwen3.5:0.8b with
`OLLAMA_NUM_PARALLEL=3`. Its absolute times (seconds) say nothing about a
Mac. It does settle four server facts, though, and one fact about our prompt.

- **Ollama `/v1` ignores `n`.** A request with `n=3` returns one choice. The
  `n` strategy is unavailable on Ollama.
- **Ollama `/v1` honors `logprobs`/`top_logprobs` and continues a trailing
  assistant message.** The `branch` strategy produced 3 distinct candidates.
  At 5 words its time to the third candidate was 0.31× the time of one cold
  candidate, though that ratio came from the run before the sweep's
  cache-state fix described below.
- **Our `basic` prompt defeats Ollama's prefix cache.** Here is what the
  1-token TTFT measured:

  | Request                   | TTFT                 |
  | ------------------------- | -------------------- |
  | Cold prefix               | 5.8 s                |
  | Same prompt again         | 0.57 s               |
  | Prefix plus the next word | 5.5 s (0.95 of cold) |

  The typed text sits in the middle of the template. The common prefix
  between two consecutive triggers is therefore only the head of the
  template plus the old text, and everything after it is prefilled again.
  This is item 2 of section 5, measured. Ollama's slot choice with 3
  parallel slots may add to it, which a Mac run with
  `OLLAMA_NUM_PARALLEL=1` would separate.

- With every trigger aborting the previous one, 93% of word triggers were
  superseded before their first token. On this CPU the prefill alone is
  longer than the time between two words.

That first run let the first strategy of each length pay a cold prefill
that the later strategies reused. The sweep now primes every sample with the
previous word's trigger, so all strategies start from the cache state that
typing leaves. Re-run before reading any `cost vs 1` ratio.

## 3. What MTPLX offers (vendor claims, PyPI 2.13.3, 2026-11-24)

- Apple Silicon M1 or newer, macOS 14 or later, Python 3.11 or later,
  Apache-2.0.
- `mtplx serve --model … --port 8000` serves an OpenAI-compatible API
  (`/v1/chat/completions` and `/v1/completions`, streaming), `/metrics`, and
  a warm-prefix session cache.
- **Self-reported** speedups:
  - about 1.6× on a 16 GB M4 Mac mini and 2.24× on an M5 Max;
  - Qwen3.5-4B: 133.6 → 227.8 tok/s (1.71×, depth 3);
  - Qwen3.6-27B: 2.69×, at temperature 0.6 with 192-token generations.

  These are long generations measured on high-end hardware.

- The page says nothing about `n > 1` or batching.
- Models: Qwen3.5-4B and 9B, Qwen3.8 (27B and Flash), a Gemma4 build whose
  size is unverified, and larger models. **There is no MTP build of the
  app's default models** (Qwen3.5-0.8B, gemma-4-E2B), so MTP means switching
  to a larger model.

## 4. The two maintainer hypotheses

**"With MTP, a 10-word continuation costs about as much as a 1-word one."**
Not as stated. Latency is `TTFT + (N − 1) / rate`. MTP divides the second
term by its effective speedup; it does not remove it.

With the vendor's own Qwen3.5-4B figures, an extra ~18 tokens (10 words
against 1):

- costs about 135 ms at 134 tok/s;
- costs about 80 ms at 228 tok/s with MTP.

On an M1 to M3 the absolute times are larger and the claimed ratio is
smaller. Short generations also amortize less of the drafting overhead, so
the speedup at 10 to 20 tokens can be well below the 192-token figure.

What MTP can do is flatten the length curve enough that 10 words fit the
same budget 5 words fit today. The sweep's `single` rows at 1, 3, 5 and 10
words, with and without MTP on the same weights, measure exactly this; the
acceptance column says how often the drafts hold. **To be measured.**

**"Several variants in one go would cost less."** Very likely yes, and it is
independent of MTP. Decode on Apple Silicon is memory-bandwidth bound, so
decoding 3 sequences in one batch should cost far less than 3× one sequence,
and the prompt is prefilled once. This is an expectation.

Today's sequential triple pays three full latencies before the last
candidate. The sweep reports `cost vs 1` for each strategy:

- `sequential` (today);
- `parallel` (server slots);
- `n` (one request; Ollama 0.33.3 `/v1` ignores it, measured above, and
  the benchmark reports "unsupported" when a server returns fewer choices);
- `branch` (the top-3 first tokens of one forward pass, each continued).

`branch` guarantees three different openings, which the temperature ladder
does not. It needs `logprobs` and either `/v1/completions` or a server that
continues a trailing assistant message. Support differs per server and is
detected per run.

## 5. Changes worth making whatever the backend

Each item says whether it is implemented.

1. **Predict on word boundaries only.** This is the maintainer's decision of
   2026-12-06, implemented on 2026-12-07 (section 1, Trigger).

2. **Context last.** Implemented on 2026-12-07 (section 1, Request).
3. **One round for the three candidates.** Implemented on 2026-12-07 for
   Ollama as concurrent requests on the cached prefix (section 1,
   Candidates). On the benchmark's mock (Ollama-like: no `n`, 3 slots,
   2 ms per prompt token, 15 ms per decode step), the time to the third
   candidate of an idle 5-word sweep went from 4358 ms (sequential, before)
   to 1304 ms (concurrent, after), about one candidate's time; the replay's
   p50 time to all candidates went from 10340 to 3632 ms. The prefix-cache
   change of item 2 brought the extended/cold TTFT ratio from 0.93 to 0.21
   on the same mock. These are mock numbers; a real server's ratio is still
   to be measured.
4. **Abort at the server.** Verified on the mock on 2026-12-07 (section 1,
   Cancellation): the drivers' kill stops a server that honors the
   disconnect, for every candidate in flight. `mlx_lm.server` keeps one
   request in flight (its candidates stay one after another, see item 3).
   Whether a given Ollama version stops needs the replay phase on a real
   server.
5. **Fix the three temperature ladders.** Implemented on 2026-12-07
   (section 1, Candidates).
6. **Partial words.** With word-boundary triggers this mostly disappears. A
   prediction fired after a pause inside a word would need token healing:
   back off the last partial token and constrain the first generated token
   to extend it. None of the current backends offers that through the
   OpenAI API, so the word-boundary trigger is the practical fix.

## 6. Equivalents on other runtimes and OSes

- **llama.cpp server** (all OSes):
  - `--parallel N` slots with continuous batching;
  - `cache_prompt`, the per-slot prefix cache, on by default;
  - classic speculative decoding with a draft model
    (`--model-draft`, `--draft-max`), for example Qwen3.5-0.8B drafting for
    4B;
  - draft counters in `timings`, read by the benchmark.

  It is the most flexible cross-platform choice for items 3 and 4.

- **Ollama**: `OLLAMA_NUM_PARALLEL` gives concurrent slots. No speculative
  or MTP decoding is exposed (unverified for the latest release). On
  0.33.3, `/v1` ignores `n` but serves `top_logprobs` and continues a
  trailing assistant message (measured), so `branch` works there.
- **MLX-LM** (macOS): the plain baseline for MTPLX. Its server batching and
  `n` support are unverified.
- **vLLM** (Linux with an NVIDIA GPU) supports MTP speculative decoding for
  Qwen MTP checkpoints and continuous batching. This is from vLLM's
  documentation; the exact flags are unverified here. It does not match the
  typical laptop without a discrete GPU.
- **Windows** has no MTP runtime known to this analysis. llama.cpp with a
  draft model is the closest equivalent.

## 7. Recommendation, conditional on the Mac numbers

Run `node tools/bench/ai-keystroke/suite.cjs --install` on the Mac, then read
`comparison.md`. MTPLX is worth integrating as an optional macOS backend
(branch `feat/mtplx-backend`) only if both of these hold:

- the `mtplx-qwen3.5-4b` single-candidate time at 5 and 10 words is at most
  the `app-mlx-gemma-4-e2b` time, which means a 4B quality model at today's
  latency;
- the MTP/no-MTP pair on the same weights shows at least 1.3× at 10 words,
  with acceptance at least 0.5.

Otherwise its gain does not survive our short generations. Prefer items 2
and 3 above, which every backend and OS benefits from.

Whatever MTPLX shows, switch the candidates to the cheapest measured
one-call strategy (item 3): it targets the largest share of the time to the
last candidate. Limit triggers to word boundaries (item 1).

## 8. In-app benchmark button

Built on 2026-12-07 for macOS: Debug > Tests > « Benchmark the AI runtimes »
(`menu.debug.ai_runtime_benchmark`, `packages/services/ai/src/macos/ui/benchmark.lua`). One click
lists the pairs of `packages/services/ai/catalog/common/benchmark.json` with what this Mac says
about each (✓, or the reason: runtime or model not installed, not enough
memory, not Apple silicon), asks before it starts, then for each runnable
pair:

1. checks RAM (the catalogue's `ram_gb` against `admission.ram_share` of the
   memory) and the free disk of the logs folder;
2. starts it through the runtime entry point
   (`packages/services/ai/src/macos/engine/runtimes/control.lua`: MTPLX and MLX servers on a
   free port of 3470-3479, the owned Ollama loading the tag), and waits until
   it answers;
3. runs the sweep of `suite.cjs` ported to Lua
   (`packages/services/ai/src/common/engine/benchmark_core.lua`): the app's own request (basic
   profile, `prompt_builder_core.lua`, `policy/temperature.lua`, the line
   stops, thinking off) for 1, 3, 5 and 10 words, `single` and the app's
   `sequential` variants, each after a 1-token primer on the previous words;
4. stops the server it started (by its own task, never by name).

The workload sentences live in `packages/services/ai/catalog/common/benchmark.json`, which
`bench.cjs` reads as well.

The progress shows in the banner; a click on the row while it runs offers to
stop it after the request in flight. The report goes to
`<logs folder>/ai-benchmark/<local time>/report.md` and `report.json`, and the
end dialog has « Open report ». Nothing is downloaded: a missing model is
skipped with its reason.

Not ported (developer tool only): the `cache` and `replay` phases, the
`parallel`, `n` and `branch` strategies, TTFT (the in-app requests are not
streamed, so the first-candidate time is its end-to-end latency) and the
`--metrics-url` acceptance counters. Windows and Linux gray the row
(`platform_reason.ai_benchmark_runs_on_macos`): their drivers have no runtime
entry point for their Ollama yet; `tools/bench/ai-keystroke/suite.cjs`
measures it from a checkout.
