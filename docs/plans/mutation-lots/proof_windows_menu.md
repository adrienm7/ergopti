# Proof of the Windows clipboard, tray and password filter

Branch `mutation/proof_windows_menu`, started on 31 December from `mutation/integration-22` with the measuring tool of
`mutation/tools-maintainer-mutation-fin`. Their lots were closed before the tool confirmed each kill in a fresh
process, so these files were measured again from an empty cache, every listed equivalent included.
No shipped code changed here. One equivalent left the list.

## Settled

| File                                                          | Mutants | Killed | Timeout | Equivalent | Score |
| ------------------------------------------------------------- | ------: | -----: | ------: | ---------: | ----: |
| `{metrics}/src/windows/engine/capture/password.ahk`           |     500 |    474 |       0 |         26 | 100 % |
| `{clipboard.package}/src/windows/adapters/clipboard.ahk`      |   2,039 |  1,947 |      21 |         71 | 100 % |
| `{clipboard.package}/src/windows/adapters/editor_replace.ahk` |     423 |    411 |       0 |         12 | 100 % |
| `{ergoptia.windows}/tray/adapters/menu_font.ahk`              |   1,017 |    977 |       0 |         40 | 100 % |
| `{ergoptia.windows}/tray/adapters/notify_icon.ahk`            |     521 |    506 |       2 |         13 | 100 % |
| `{ergoptia.windows}/tray/adapters/startup_click.ahk`          |     226 |    212 |       1 |         13 | 100 % |
| `{ergoptia.windows}/tray/adapters/startup_commands.ahk`       |     148 |    144 |       0 |          4 | 100 % |
| `{ergoptia.windows}/tray/bootstrap.ahk`                       |     178 |    163 |       0 |         15 | 100 % |
| `{ergoptia.windows}/tray/state_tip.ahk`                       |     100 |     93 |       0 |          7 | 100 % |

Every kill names its test, but for the one of line 272 below. None rests on the two tests known to be unstable (« failed
recovery preserves the image and retries », « empty shutdown repairs SQL compensation »). No equivalent is stale.

- **One listed equivalent was none:** `startup_click.ahk`, `EarlyNativeFn := 0` -> `1`. The gate behaves the same with both, but
  « entry boot: a first run opens its wizard beside a named icon » reads the value of that port. The entry is removed.
- **Three mutants of `menu_font.ahk` were first « not judged »** (lines 193, 268 and 272), then killed when they were judged
  by a run that had only them left. Each was also written by hand in a checkout of its own: each fails tests of `test_menu_font*.ahk`, and the
  clean code passes them, in three orders. The tool names no test for line 272 (« the script raises as it loads »); by
  hand, « the fields of a row are where Windows puts them » fails first.
- The tool failed to confirm these three while it judged 200 mutants side by side, for a reason not found. Run the file again
  before writing a test for such a mutant.

## Open

Nothing on this host. What needs a real Windows is listed in [menu-windows-tray-clipboard](menu-windows-tray-clipboard.md) and
[metrics-windows-ingest](metrics-windows-ingest.md).

## Measured elsewhere

- `{ergoptia.windows}/menu/engine` and `tray/adapters/menu.ahk`: `mutation/menu_windows_frame_b`
  ([menu-windows-engine](menu-windows-engine.md)). A partial run of five engine files was stopped here, over older sources:
  its verdicts are of no use.
- `tray/adapters/menu_style.ahk` and the speed display, `menu/ui`, the metrics reader and the rest of the ingestion: other
  sessions.

## Resume

The verdicts are on the branch `coordination`, in `replay/proof_windows_menu/`: one `.jsonl.gz` for each configuration, with the
reports, the logs and `open.md`. Unpack each `<name>.jsonl.gz` as `.mutation-cache/<name>.jsonl`, then:

```sh
node tools/mutation/run.cjs tools/mutation/modules/menu-windows-tray-clipboard.mutation.json \
  --file='apps/ergoptia/src/windows/tray/{bootstrap,state_tip,adapters/startup_click,adapters/startup_commands,adapters/notify_icon,adapters/menu_font}.ahk' \
  --rejudge-unnamed --check-equivalents --workers=4 --report=<json outside the checkout>
```
