<div align="center">

<!-- social-preview:begin (npm run render:social-preview) -->

<img src="tools/social-preview/picture/social-preview.png" alt="Ergopti. Type like magic. Ergopti. French &amp; English layout. Comfort: Hand alternation, Max rolls, Minimal travel, Almost no same-finger bigrams. Code: Direct digits, AltGr symbols, Ctrl+ZXCV on left. Ergoptia. Type less, in any app, with any layout. Write: Hotstrings, Autocorrection, AI predictions, Form filling. Control: Tap-holds, Layers, Shortcuts, Gestures. Track: Typing speed, Words you type, Daily progress, Time per app. Layout Lab. Build your own layout. Design &amp; learn: Create &amp; modify, Analyze &amp; compare, Optimize, Practice. Free, open source, no telemetry. Windows, macOS, Linux. ergopti.fr" width="100%" />

<!-- social-preview:end -->

**An ergonomic keyboard layout for French, English and code, and Ergoptia,
the free, local-first typing-automation suite that works on any layout.**

[![CI](https://github.com/adrienm7/ergopti/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/adrienm7/ergopti/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/adrienm7/ergopti)](https://github.com/adrienm7/ergopti/releases/latest)
[![npm](https://img.shields.io/badge/npm-%40ergopti-cb3837)](https://www.npmjs.com/org/ergopti)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Website](https://img.shields.io/badge/website-ergopti.fr-31beff)](https://ergopti.fr)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/adrienm7/ergopti/badge)](https://scorecard.dev/viewer/?uri=github.com/adrienm7/ergopti)

**[ergopti.fr](https://ergopti.fr)**: demo, documentation and online emulator ·
**[ergopti.fr/ergoptia](https://ergopti.fr/ergoptia)**: the Ergoptia tour

</div>

![Base layer](apps/site/src/web/static/img/ergopti_visuel.jpg)

- **Ergopti** is an open-source layout that cuts finger travel and same-finger
  bigrams while keeping the numbers on the top row and the common shortcuts
  (<kbd>Ctrl</kbd>+<kbd>A/C/V/X/Z</kbd>) on the left hand.
- **Ergoptia** adds hotstrings that expand abbreviations (with a magic
  <kbd>★</kbd> key) and fix typos as you type, AI that predicts what comes
  next, tap-holds, trackpad gestures and typing metrics to any layout (AZERTY,
  QWERTY, Bépo…), on Windows, macOS and Linux. No account, no telemetry: the AI
  can run on your machine, and what you type leaves it only if you choose an
  online AI ([every host contacted](docs/network-connections.md)).
  The [gallery](docs/gallery.md) shows every feature in action.

## Install

| What                                                             | How                                                                                                                                                                                               |
| ---------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| The Ergopti layout                                               | The per-OS files at [ergopti.fr/utilisation](https://ergopti.fr/utilisation), or the [online emulator](https://ergopti.fr/utilisation#clavier_emulation)                                          |
| Ergoptia on Windows<!-- stage:windows --><!-- /stage -->         | `Ergoptia.exe` from the [latest release](https://github.com/adrienm7/ergopti/releases/latest); see the [Windows driver](apps/ergoptia/src/windows/README.md)                                      |
| Ergoptia on macOS<!-- stage:macos --><!-- /stage -->             | `brew tap adrienm7/ergopti && brew install --cask ergoptia`, or the release's `Ergoptia.app.zip`; see the [macOS driver](apps/ergoptia/src/macos/README.md)                                       |
| Ergoptia on Linux<!-- stage:linux --> (beta)<!-- /stage -->      | The release's `.deb`, `.rpm`, AppImage or Flatpak; see the [Linux driver](apps/ergoptia/src/linux/README.md)                                                                                      |
| Ergoptia on Android<!-- stage:android --> (alpha)<!-- /stage --> | `Ergoptia-android.apk`, a touch keyboard, from a release that carries it, or `Ergoptia-android-offline.apk` for a phone without network; [how to install it](https://ergopti.fr/download/android) |

No feature needs administrator rights. On macOS, the key-remapping engine is
installed only when a feature that needs it is turned on.

## Repository

The code is organized in modules, apps and packages, each with its own
`module.json`, README and tests. [docs/WHERE.md](docs/WHERE.md), generated from
the module manifests, lists every module and says where each task is done.

| Folder                                       | What it holds                                                                                                   |
| -------------------------------------------- | --------------------------------------------------------------------------------------------------------------- |
| [`apps/`](apps)                              | The applications: the [website](apps/site/README.md) and the [promotional video](apps/video/README.md)          |
| [`packages/`](packages)                      | Reusable packages in four groups (`layout`, `analysis`, `features`, `services`), published as `@ergopti/<name>` |
| [`apps/ergoptia/`](apps/ergoptia)            | The Ergoptia drivers (`windows`, `macos`, `linux`) and their shared sources (`common`)                          |
| [`tools/`](tools), [`docs/`](docs/README.md) | Builds, generators, gates and tests; the engineering documentation                                              |

## Contributing

Issues and pull requests are welcome, in English. Start with
[CONTRIBUTING.md](CONTRIBUTING.md), [AGENTS.md](AGENTS.md) and the
[development guide](docs/development.md). [docs/TESTING.md](docs/TESTING.md)
runs every suite the way CI does, and [CI and releases](docs/tooling/ci-and-releases.md)
explains the pipeline, the release channels and the package publication.
Commits follow [Conventional Commits](https://www.conventionalcommits.org/)
with a module scope.

## Code signing policy

Windows releases are being prepared for free code signing provided by
[SignPath.io](https://about.signpath.io), with a certificate issued to
[SignPath Foundation](https://signpath.org). Until that signing is active,
`Ergoptia.exe` is published unsigned.

- Only `Ergoptia.exe`, built from this repository by the
  [Windows workflow](.github/workflows/ci-windows.yml) on a GitHub-hosted
  runner, is submitted for signing. No binary built elsewhere is signed.
- Committers and reviewers:
  [the members of this repository](https://github.com/adrienm7/ergopti/graphs/contributors).
  Changes from other contributors are reviewed by a maintainer before they are
  merged.
- Approver: [Adrien MOYAUX](https://github.com/adrienm7) approves every signing
  request by hand.
- Every team member uses multi-factor authentication on GitHub and on SignPath.

### Privacy

Ergoptia runs locally. This project has no server, and the application sends
nothing about you or what you type to anyone. Its network requests are:

- **Components from official sources**: the keyboard layout files you select
  are downloaded from this repository, and on macOS the key-remapping engine
  comes from its official release once a feature that needs it is turned on.
- **Update checks**: once a day by default, it asks the GitHub API for the
  latest release of this repository, and downloads the release asset when you
  accept an update. The About menu changes the frequency or turns the checks
  off ("never").
- **Optional AI features**: only once you enable them, it talks to the local
  Ollama or MLX server you chose, and downloads that runtime or the models you
  pick from their official sources.
- **Bug reports**: only when you choose to report one, it opens a prefilled
  GitHub issue in your browser, which you review before posting.

The typing metrics are off by default on a computer and on by default in the
phone keyboards, whose settings turn them off. Their data stays on your computer
or your phone and nothing is uploaded. The phone keyboards keep numbers per day
only, never the text nor the application, and count nothing in a password or
private field; iOS tells a keyboard of password fields only. On a computer, content exclusions and optional payload
encryption have platform-specific boundaries; they do not guarantee that every
retained artifact or activity field is excluded or encrypted. See the
[metrics privacy notes](apps/ergoptia/docs/security/keystats_privacy.md),
the [audited metrics limitations](docs/audits/platform-parity/2026-11-04-deep/report.md)
and the [platform inventory](apps/ergoptia/docs/platform-inventory.md).

## License

[MIT](LICENSE) © Adrien MOYAUX
