<!-- packages/services/ai/README.md -->

# @ergopti/ai

Runs local and remote language models for text prediction: the model
catalogue, the Ollama and MLX servers it installs, and the request engine of
each driver.

## Purpose

The app predicts the end of a word or a sentence with a language model: a
local server it installs and owns (Ollama on every system, MLX on Apple
Silicon) or a remote provider with the user's key. This package holds what
the three drivers share for that (the catalogue, the defaults, the policies
and the request engine) and each driver's engine and adapters. The AI menus,
the prompt editor and the model browser are views and stay in the app
(restructure plan section 9.2).

The drivers still load these files from the app tree, under `ai/` of the
shared and per-driver folders: each is a generated mount of this package
(manifest/paths.json `mounts`, restructure plan section 9.12), byte-identical,
so the Lua module names, the AutoHotkey includes, the Python adapters and the
bundles are unchanged. Edit the files here, never a mount; `npm run gen` and
the pre-commit hook rewrite it.

## Public API

The public entry is `catalog/common/models.json`, the model catalogue (name,
size, memory estimate, engine compatibility). `src/common/engine/` is the
shared Lua engine (request plans, prediction, policies, local servers, the
API clients) and `src/common/adapters/python/` the managed Ollama helpers;
`src/<os>/engine/` and `src/<os>/adapters/` hold each driver's side.

## Data

`catalog/common/` holds the hand-edited JSON every driver reads:
`defaults.json` (every AI scalar, one source), `models.json`,
`profiles.json`, `api_providers.json`, `inference.json` (stop sequences),
`backends.json`, the managed Ollama and MLX runtime pins, its README and the
Python validators of two of these files.
`src/windows/data/` holds the AutoHotkey projections of those policies,
mounted beside the JSON. `_generated/macos/` holds the managed Python and
network-retry scripts the codegen writes.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:llm-model-single-source
```

The single-source gates of the catalogue (`test:llm-stop-sequences-single-source`,
`test:llm-backend-brands-single-source`, `test:ollama-port-single-source`)
and each driver's ai tests, which still live in its `tests/` folder, cover
the rest. The Node gates need only Node; each driver's tests run on its own
system.

## How to add…

- A model: add it to `catalog/common/models.json` with its size, memory
  estimate and engines, then run `npm run gen`.
- A default: change `catalog/common/defaults.json`; never redeclare it in
  driver code.
- A remote provider: add it to `catalog/common/api_providers.json`, then run
  `npm run gen` and `npm run test:llm-provider-retirements`.
