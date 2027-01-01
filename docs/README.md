<!-- docs/README.md -->

# What is in docs/

The only checklist is [`TODO.md`](../TODO.md) at the repository root: open work,
maintainer checks and open questions all live there. Nothing in this folder is
a task list.

- [`ERGOPTI_PLUS.md`](ERGOPTI_PLUS.md): how the project works and how to change
  it, with step-by-step runbooks (in French).
- [`development.md`](development.md): how to build and test the website and each
  driver, moved from the root README.
- [`gallery.md`](gallery.md): the layout's layers, the feature list and the
  clips of every Ergoptia feature.
- [`apps/ergoptia/docs/platform-inventory.md`](../apps/ergoptia/docs/platform-inventory.md):
  the generated behavior and configuration inventories and the platform parity
  audits, kept with the app.
- [Create an extension](https://ergopti.fr/learn/how-to-create-an-extension): a page of the site, for
  people who add their own hotstrings and menu. Its example is
  [`apps/ergoptia/src/common/extensions/ergopti-demo/`](../apps/ergoptia/src/common/extensions/ergopti-demo/),
  which no package ships.
- [`network-connections.md`](network-connections.md): every host the app
  contacts, when and what it sends; the Configuration menu opens it.
- [`TESTING.md`](TESTING.md): how to run every test suite locally exactly as CI
  does, and how to read a red CI check.
- [`glossary.md`](glossary.md): the technical terms of the code; a test checks
  it against the code.
- [`memory/`](memory/README.md): short lessons that stop the same bug coming
  back, read by agents and developers before touching an area.
- [`design/`](design/): the repository structure plan and its move map. A
  module's own design documents live in its `docs/` folder, next to its code:
  [`apps/ergoptia/docs/design/`](../apps/ergoptia/docs/design/) for the drivers
  (developer mode, shortcuts model, Windows input hooks, owned runtimes, the
  proxy relay), and `packages/<group>/<package>/docs/` for a package (the
  layout analysis, editor, optimizer and hotstring templates).
- [`howto/`](howto/README.md): short contributor recipes (add a language or a
  layout, publish a package, debug a Windows keyboard stall), checked against
  the tree.
- [`tooling/`](tooling/): repository-wide maintainer how-tos (RTK, CI and
  releases, update signing, SignPath application, repository paths, field
  report coverage, and the native DLL build its pinned recipe cites). The
  Windows driver's other how-tos (live checks, diagnostics, antivirus false
  positives, proxy relay testing) are in
  [`apps/ergoptia/docs/tooling/`](../apps/ergoptia/docs/tooling/).
- [`audits/`](audits/): the three 28 October audit handovers (their evidence
  archives are in Git history: `git show 6d46dc93:<path>`), two data files that a test or a tool reads, and
  the [study of the public layout analyzers](../packages/analysis/analyzer/docs/layout-analysers/report.md).

Older handovers, prompts and reports were removed on 29 October; they stay in
Git history at commit `49c62d77a1`.
