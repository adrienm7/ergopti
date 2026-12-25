<!-- tools/lib/README.md -->

# Shared code of the tools

Modules that several generators, checks or CI scripts load. A script that
someone runs is not here: see `tools/codegen/`, `tools/dev/` and `tools/ci/`.
Code that only the checks need is in `tools/test/lib/`.

Every tool may need the files at this level: they turn a path id of
`manifest/paths.json` into a path (`repo-paths.cjs`, `RepoPaths.psm1`,
`repo_root.sh`) and find the folders of each driver (`paths.cjs`, `paths.py`).

| To…                                                               | Open                |
| ----------------------------------------------------------------- | ------------------- |
| Read the modules of the repository, or follow a moved file        | `modules/`          |
| Read the features, settings and onboarding pages of the app       | `features/`         |
| Read the tray menus, and what each driver does for a row          | `menu/`             |
| Read a layout source, a key name or a keyboard form               | `layouts/`          |
| Count what a text or a typist does on a layout                    | `layouts/analysis/` |
| Read the hotstring catalogue, or import hotstrings                | `hotstrings/`       |
| Read what the site shows, and its competitors tables              | `site/`             |
| Read the source of a driver: Lua, AutoHotkey, its logs            | `drivers/`          |
| Know a product name, an identifier or a deprecation               | `product/`          |
| Measure sentences, French, figures, HTML, TOML or the locale list | `text/`             |
| Compute a color or what a color-blind reader sees                 | `colors/`           |
| Judge the quality of code, and keep a count from rising           | `quality/`          |
| Run Git, Bash or Python, or write a generated file, on any system | `host/`             |
