<!-- docs/network-connections.md -->

# Network connections

Every host Ergoptia contacts, when, and what it sends. The menu opens this page
from **Configuration › Network connections…**, at the version you have installed.

Ergoptia has no account, no telemetry and no crash upload: metrics and crash
reports stay in files on your computer. It does use the network, as follows.

## Without you asking

| Host             | When                                                                                                                           | What it sends                                                                                |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------- |
| `api.github.com` | Update check: 30 seconds or more after the start, then once a day. **Version / Updates** changes the interval or turns it off. | A request for the public release list, with a fixed program name. No version, no identifier. |
| `github.com`     | Same check, only when `api.github.com` does not answer.                                                                        | Same.                                                                                        |

Any HTTPS request can also make the system contact your proxy's configuration
address (PAC or WPAD), if you use one. On Windows, it can also contact the
certificate authority of the site, to check that its certificate was not revoked.

## The phone keyboard

The application everybody gets carries the words, the hotstrings and the layouts of
every language, and on Android every style of emojis: it downloads nothing, and
never looks for anything by itself.

**Files of the languages** (the light application only). It downloads from `github.com` the
words and the hotstrings of the languages you choose, the names of the emojis and
the rarer layouts. About once a week, while nobody types, it reads the signed list
of these files at `raw.githubusercontent.com`, to download those that changed. A
switch of the settings stops this look, and a button makes it at once. No
identifier, no list of languages and nothing you type is sent; GitHub sees the IP
address and the file asked for, so the language. On Android the style of emojis you
choose comes from `github.com` too.

## When you use a feature

| Host                                 | When                                                                                                      | Systems                                  |
| ------------------------------------ | --------------------------------------------------------------------------------------------------------- | ---------------------------------------- |
| `api.github.com`, `github.com`       | You check for updates, read the release notes or install an update.                                       | All                                      |
| `raw.githubusercontent.com`          | You open the layout manager, install a layout, or load a sample text in the editor or the typing trainer. | All                                      |
| `raw.githubusercontent.com`          | You install an update (signed update list).                                                               | macOS                                    |
| `api.github.com`                     | You open the Diagnostics window (reachability test).                                                      | All                                      |
| `github.com`                         | You install the key remapping driver, Ollama or the managed Python.                                       | macOS; Ollama: all; Python: macOS, Linux |
| `registry.ollama.ai`                 | You download an Ollama model.                                                                             | All                                      |
| `pypi.org`, `files.pythonhosted.org` | You install the MLX engine or the application cloner's Python modules, or run the network check.          | macOS                                    |
| `huggingface.co`                     | You download an MLX model, or save a Hugging Face token (the token is sent, to check it).                 | macOS                                    |

These sites hand large files to their own storage servers, whose names they can
change: `release-assets.githubusercontent.com` for GitHub, a
`r2.cloudflarestorage.com` address for Ollama, and Hugging Face's own.

## Only if you turn it on

**Typing metrics** (off by default). On macOS and Linux, while metrics are
recorded, the name `dns.msftncsi.com` is looked up to know whether the Internet
is reachable. Only the name is asked for; nothing is sent to that host. The
metrics themselves are not sent anywhere.

**GIFs and memes in the phone keyboard** (off by default, Android). When you
open the search, the last words you wrote (four at most) are sent to the site
you chose, with your key. So are the words you type in it. That site is
`api.klipy.com`, `api.giphy.com` or `api.imgflip.com`. The pictures then come
from the storage servers these sites name. Nothing is sent before you open the
search.

**Style of the emojis in the phone keyboard** (that of the phone by default,
Android). The font of the style you choose is downloaded once from
`github.com`. Nothing you type is sent.

**Remote AI** (off by default). A local model runs on your computer. If you add
a remote provider, Ergoptia sends it your key, the model name and the request.
Depending on the feature, the request holds:

- for predictions, the text you are typing, up to the context length you set;
- for actions, the selected text;
- for the assistant, the application name and window title;
- for screen reading, a screenshot.

Predictions are sent on their own after a typing pause. Only the provider you
chose is contacted:

- At its own address:
  - `api.openai.com`
  - `api.anthropic.com`
  - `generativelanguage.googleapis.com`
  - `api.x.ai`
  - `api.mistral.ai`
  - `api.deepseek.com`
  - `api.cohere.ai`
  - `api.cerebras.ai`
  - `openrouter.ai`
  - `api.groq.com`
  - `api.together.xyz`
  - `api.fireworks.ai`
  - `api.perplexity.ai`
  - `api.moonshot.ai`
  - `dashscope-intl.aliyuncs.com`
  - `api.z.ai`
  - `api.minimax.io`
  - `api.siliconflow.com`
  - `api.deepinfra.com`
  - `api.sambanova.ai`
  - `router.huggingface.co`
  - `integrate.api.nvidia.com`
  - `api.tokenfactory.nebius.com`
  - `api.novita.ai`
  - `api.hyperbolic.ai`
  - `api.scaleway.ai`
  - `oai.endpoints.kepler.ai.cloud.ovh.net`
  - `api.upstage.ai`
  - `api.ai21.com`
  - `api.venice.ai`
  - `ai-gateway.vercel.sh`
  - `api.poe.com`
  - `api.featherless.ai`
  - `api.inceptionlabs.ai`
  - `llm.chutes.ai`
  - `router.requesty.ai`
  - `inference.baseten.co`
  - `api.reka.ai`
  - `api.stepfun.ai`
  - `ark.cn-beijing.volces.com`
  - `qianfan.baidubce.com`
  - `spark-api-open.xf-yun.com`
  - `api.baichuan-ai.com`
  - `api.cloudflare.com`
  - `app.backboard.io`
  - `api.typesafe.ai`
- With your own address:
  - `{resource}.openai.azure.com`
  - `bedrock-runtime.{region}.amazonaws.com`
  - `{workspace}` (Databricks)
  - `{account}.snowflakecomputing.com`
  - `{region}.ml.cloud.ibm.com` (signs in at `iam.cloud.ibm.com`)
  - `aiplatform.googleapis.com` (signs in at `oauth2.googleapis.com`)
- Any other address you type yourself.

## Pages opened in your browser

A web search, a link you configured, a release page, a model page on
`ollama.com` or `huggingface.co`, or « Report a bug » opens in your browser. A
web search carries the selected text; the bug form is filled with the version,
the system and a short diagnosis, and nothing is sent until you submit it.

## On this computer only

The local AI engines are reached on `127.0.0.1`. That traffic does not leave the
computer.
