<!-- packages/services/ai/README.md -->

# @ergopti/ai

A catalogue that lets your users choose a language model.

- **Remote providers**: over fifty, with the address of their API, its dialect and a sensible first model.
- **Local servers**: Ollama's neighbours, from LM Studio to llama.cpp, with the address each listens on.
- **Open models**: who made each one, and the disk and memory it needs with Ollama or MLX, so you offer only what the
  computer can run.

It is data and three functions, without a dependency or a request: calling the model stays yours.

```sh
npm install @ergopti/ai
```

<!-- example -->

```js
import { listLocalServers, listModels, listProviders } from '@ergopti/ai';

const mistral = listProviders().find(({ id }) => id === 'mistral');
console.log(mistral?.label, mistral?.baseUrl, mistral?.format);

const lmStudio = listLocalServers().find(({ id }) => id === 'lmstudio');
console.log(lmStudio?.baseUrl);

const fits = listModels({ engine: 'ollama', maxRamGb: 8 });
console.log(fits.every(({ memory }) => memory.ollama && memory.ollama.ramGb <= 8));
```

It prints:

```text
Mistral https://api.mistral.ai/v1 openai
http://127.0.0.1:1234/v1
true
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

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

npm receives `src/common/index.js` (`listProviders`, `listLocalServers`,
`listModels`) and the three files it reads.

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
the rest. `tests/common/unit/` holds the cases every driver replays (requests,
replies, local servers, temperatures, prompts). The Node gates need only Node; each driver's tests run on its own
system.

## How to add…

- A model: add it to `catalog/common/models.json` with its size, memory
  estimate and engines, then run `npm run gen`.
- A default: change `catalog/common/defaults.json`; never redeclare it in
  driver code.
- A remote provider: add it to `catalog/common/api_providers.json`, then run
  `npm run gen` and `npm run test:llm-provider-retirements`.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[LanguageTool](https://languagetool.org/)**, compared with LanguageTool 6.6 (offline package) on 2026-12-21 (Windows, macOS, web; open-source, Free plan; Premium paid (price not shown); Teams available).
- **[Grammarly](https://www.grammarly.com/)**, compared with current release, no version stated on 2026-12-21 (Windows, macOS, iOS, Android; proprietary, Free $0/month; Pro $12/member/month billed annually ($30 monthly); Enterprise via sales).
  - Deliberate difference: Grammarly sends text to its cloud; Ergoptia's AI runs locally by default.
- **[Apple Intelligence Writing Tools](https://www.apple.com/apple-intelligence/)**, compared with Built into macOS 27 on 2026-12-21 (macOS, iOS; proprietary, No price stated; some server features have daily usage limits).
- **[Ollama](https://ollama.com/)**, compared with Ollama v0.40.25 on 2026-12-21 (macOS, Windows, Linux; open-source, free).
  - Deliberate difference: Ergoptia manages an Ollama runtime itself rather than competing with it.
- **[LM Studio](https://lmstudio.ai/)**, compared with LM Studio 0.4.32 on 2026-12-21 (macOS, Windows, Linux; proprietary, free under its terms of use).

<!-- competitors:end -->
