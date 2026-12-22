<!-- tools/bench/ai-keystroke/README.md -->

# AI keystroke benchmark

Measures what an AI prediction backend can deliver to ErgoptiPlus while the
user types, with the requests the drivers really send. The analysis and the
verdict on MTP (MTPLX) are in
[packages/services/ai/docs/ai-prediction-latency.md](../../../packages/services/ai/docs/ai-prediction-latency.md).

- `bench.cjs` benchmarks one OpenAI-compatible endpoint that is already
  running (MTPLX, Ollama `/v1`, llama.cpp `llama-server`, `mlx_lm.server`,
  a remote API).
- `suite.cjs` runs the whole comparison by itself: for each runtime and model
  pair of `runtimes.json`, it checks RAM and free disk, installs the runtime
  (with `--install`), starts a private server on its own port, benchmarks
  it, stops it, then writes `comparison.md`.
- `--mock` replaces the server with a deterministic mock (prefill and decode
  cost model, simulated multi-token decoding). CI runs it through
  `npm run test:ai-keystroke-bench`.

Node 22 or later is the only requirement. There are no npm dependencies.

The app runs the same sweep in-app on macOS (Debug > Tests > « Benchmark the
AI runtimes »), through the runtime entry point
`packages/services/ai/src/macos/engine/runtimes/control.lua`; both read their typing
workload from `packages/services/ai/catalog/common/benchmark.json`.

## What it measures

The request is built from the shared sources the drivers read
(`packages/services/ai/catalog/common/defaults.json`, `inference.json`, `profiles.json` and
`PromptBuilder.js`):

- the `basic` profile;
- the last 500 characters of context;
- `max_tokens = max(15, 6 × words + 10)`;
- the line stop sequences;
- candidate temperatures 0.10 / 0.44 / 0.68, the shared ladder of every driver.

`--api=completions` replays the macOS MLX line mode instead: the bare last
240 code points sent to `/v1/completions`.

| Phase    | Question it answers                                                                                                                                                                                                                                                                                                                                |
| -------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `sweep`  | How do latency and decode rate grow with the continuation length (1, 3, 5, 10 words), and what do 3 variants cost compared with 1 for each strategy? The server is idle; times count from the trigger.                                                                                                                                             |
| `cache`  | Does the server reuse the previous trigger's prefill? It compares the TTFT of a 1-token request after an unrelated prompt (cold), for the prefix plus the next word (extended), and for the identical prompt.                                                                                                                                      |
| `replay` | What does a typist see? It types each sentence at `--key-interval-ms` and fires at every completed word (`--trigger=letter` fires at every letter). A new trigger aborts the request in flight. It reports the share of triggers whose first or last candidate arrives before the next trigger, and the time and tokens spent on aborted requests. |

The variant strategies (`--strategies`) are:

- `single`: one candidate; this is the baseline.
- `sequential`: 3 requests one after another. This is what every driver does
  today.
- `parallel`: 3 concurrent requests. They overlap only if the server has
  several slots.
- `n`: one request with `n=3`. The report says when the server ignored `n`.
- `branch`: one 1-token request with `top_logprobs=3`, then 3 continuations,
  each forced to start with a different first token.

The acceptance column fills when the server reports draft or accepted
counters, either in its responses (llama.cpp `timings.draft_n` and
`draft_n_accepted`) or on `--metrics-url`. A `THINKING ON` note means the
model spent tokens on reasoning, so its times are not valid.

## Running it on the Mac (Apple Silicon)

Run everything from the repository root. Times are given in Paris time in
the reports.

### One command: the whole comparison

```bash
node tools/bench/ai-keystroke/suite.cjs --list        # the pairs it knows
node tools/bench/ai-keystroke/suite.cjs --install     # install what is missing, run every Mac pair
```

What this does:

- With `--install`, MTPLX and MLX-LM go into private virtual environments
  under `.bench-runtimes/venvs/`. These use `uv` when it is on PATH, otherwise
  `python3`; MTPLX needs Python 3.11 or later. Ollama and llama.cpp are
  installed with Homebrew.
- Models land in the standard caches (`~/.cache/huggingface`,
  `~/.ollama/models`). A model that is already there is reused and is not
  counted against the free-disk check.
- Reports go to `.bench-runtimes/reports/<Paris time>/`: one folder per pair
  with `report.md`, `report.json` and `server.log`, plus `comparison.md` and
  `comparison.json`.
- Ctrl-C stops the run after the request in flight and still stops the
  server.

To run a subset or shorten the run, pass benchmark options after `--`:

```bash
node tools/bench/ai-keystroke/suite.cjs --only=mtplx-qwen3.5-4b,mtplx-qwen3.5-4b-no-mtp,mlx-lm-qwen3.5-4b -- --prefixes=4 --repeats=2
```

### By hand, one server at a time

(a) MTPLX with an MTP Qwen model. This uses port 8000, MTPLX's default.

```bash
python3 -m venv ~/mtplx-venv && ~/mtplx-venv/bin/pip install mtplx
~/mtplx-venv/bin/mtplx serve --model Youssofal/Qwen3.5-4B-MTPLX-Optimized-Speed --port 8000
# second terminal:
curl -s http://127.0.0.1:8000/v1/models          # use the id it prints as --model
node tools/bench/ai-keystroke/bench.cjs --base-url=http://127.0.0.1:8000/v1 \
  --model=Youssofal/Qwen3.5-4B-MTPLX-Optimized-Speed --label=mtplx-qwen3.5-4b \
  --metrics-url=http://127.0.0.1:8000/metrics
```

For the same weights without MTP, restart the server with `--no-mtp` and run
the same command with `--label=mtplx-qwen3.5-4b-no-mtp`. The MTPLX page
documents `--no-mtp` for AR-only models; whether it also turns MTP off on an
MTP build is unverified. If it does not, compare against (b).
`mtplx tune --model <model> --retune` picks the draft depth that is fastest on
this Mac, and is worth running once first.

(b) The same model size without MTP.

```bash
# MLX-LM
~/mtplx-venv/bin/pip install mlx-lm      # or its own venv
~/mtplx-venv/bin/mlx_lm.server --model mlx-community/Qwen3.5-4B-MLX-4bit --host 127.0.0.1 --port 8081
node tools/bench/ai-keystroke/bench.cjs --base-url=http://127.0.0.1:8081/v1 \
  --model=mlx-community/Qwen3.5-4B-MLX-4bit --label=mlx-lm-qwen3.5-4b

# Ollama (a private server on 11436: the user's 11434 and the app's 11435 are left alone)
OLLAMA_HOST=127.0.0.1:11436 OLLAMA_NUM_PARALLEL=3 ollama serve &
OLLAMA_HOST=127.0.0.1:11436 ollama pull qwen3.5:4b
node tools/bench/ai-keystroke/bench.cjs --base-url=http://127.0.0.1:11436/v1 \
  --model=qwen3.5:4b --label=ollama-qwen3.5-4b --extra-body='{"reasoning_effort":"none"}'

# llama.cpp (3 slots, so "parallel" and "n" really overlap; --jinja so the thinking switch applies)
brew install llama.cpp
llama-server -hf unsloth/Qwen3.5-4B-GGUF:Q4_K_M --host 127.0.0.1 --port 8082 --parallel 3 --metrics --jinja
node tools/bench/ai-keystroke/bench.cjs --base-url=http://127.0.0.1:8082/v1 \
  --model=qwen3.5-4b --label=llama.cpp-qwen3.5-4b --metrics-url=http://127.0.0.1:8082/metrics
```

The GGUF repository name is unverified. Any Qwen3.5-4B Q4_K_M GGUF gives a
comparable run. With llama.cpp you can add speculative decoding with a draft
model: `--model-draft <Qwen3.5-0.8B GGUF> --draft-max 8`. This is the
non-MTP counterpart of what MTPLX does.

(c) The app's current setup. The macOS default is the MLX backend with
gemma-4-E2B-it, which sends `/v1/completions` on port 3460. While the app's
MLX server is running:

```bash
MODEL=$(curl -s http://127.0.0.1:3460/v1/models | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"][0]["id"])')
node tools/bench/ai-keystroke/bench.cjs --base-url=http://127.0.0.1:3460/v1 --api=completions \
  --model="$MODEL" --label=app-mlx-gemma-4-e2b
```

If you use the Ollama backend instead, the app's managed Ollama listens on
`127.0.0.1:11435`: `--base-url=http://127.0.0.1:11435/v1 --model=gemma4:e2b`.
Whether the managed Ollama accepts a client other than the app is unverified;
the `app-*` pairs of the suite start their own copy if it does not.

## Useful options

| Option                     | Default                                              | Meaning                                              |
| -------------------------- | ---------------------------------------------------- | ---------------------------------------------------- |
| `--phases`                 | `replay,sweep,cache`                                 | phases to run                                        |
| `--words`                  | `1,3,5,10`                                           | continuation lengths of the sweep                    |
| `--strategies`             | all five                                             | variant strategies of the sweep                      |
| `--variants`               | 3 (`llm_num_predictions`)                            | candidates per trigger                               |
| `--trigger`                | `word`                                               | `letter` fires at every keystroke (live mode)        |
| `--key-interval-ms`        | 180                                                  | typing speed of the replay (180 ms ≈ 65 wpm)         |
| `--replay-strategy`        | `sequential`                                         | how the replay gets its candidates                   |
| `--replay-words`           | 15 (`llm_max_words`)                                 | continuation length of the replay                    |
| `--prefixes` / `--repeats` | 6 / 1                                                | sweep samples                                        |
| `--api`                    | `chat`                                               | `completions` for the MLX line mode                  |
| `--extra-body`             | `{"chat_template_kwargs":{"enable_thinking":false}}` | JSON merged into every request                       |
| `--metrics-url`            | none                                                 | Prometheus or JSON counters to diff (MTP acceptance) |
| `--summary-only`           | off                                                  | leaves the samples out of `report.json`              |
| `--out`                    | `.bench-runtimes/reports/…`                          | report folder                                        |

CI dry run: `node tools/bench/ai-keystroke/bench.cjs --mock --mock-mtp-depth=3 --mock-acceptance=0.6`.
