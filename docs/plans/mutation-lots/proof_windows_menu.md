# Proof of the Windows clipboard, tray and password filter

Branch `mutation/proof_windows_menu`, started on 31 December from `mutation/integration-22` with the measuring tool of
`mutation/tools-maintainer-mutation-fin`. Their lots were closed before the tool confirmed each kill in a fresh
process, so these files were measured again from an empty cache, every listed equivalent included.
No shipped code, no test and no equivalent changed here.

## Settled

| File                                                          | Mutants | Killed | Timeout | Equivalent | Score |
| ------------------------------------------------------------- | ------: | -----: | ------: | ---------: | ----: |
| `{metrics}/src/windows/engine/capture/password.ahk`           |     500 |    474 |       0 |         26 | 100 % |
| `{clipboard.package}/src/windows/adapters/clipboard.ahk`      |   2,039 |  1,947 |      21 |         71 | 100 % |
| `{clipboard.package}/src/windows/adapters/editor_replace.ahk` |     423 |    411 |       0 |         12 | 100 % |

Every kill names its test. None rests on the two tests known to be unstable (« failed recovery preserves the image and
retries », « empty shutdown repairs SQL compensation »). No equivalent is stale.

## Open

- **Six files of `{ergoptia.windows}/tray`** (2,190 mutants): `bootstrap.ahk`, `state_tip.ahk` and, under `adapters/`,
  `startup_click.ahk`, `startup_commands.ahk`, `notify_icon.ahk`, `menu_font.ahk`. The run was stopped for the push of
  this page with one mutant still to judge. Its report was not written, so no score is given and its survivors are not
  known.
- `test_menu_font.ahk` gave unstable answers for lines 193-195, 268, 270 and 311 of `menu_font.ahk`: the tool counted
  no kill from them. Read what the final report says of these lines.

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
