# Open points of proof_windows_menu

Written by the measuring script. Nothing here was repaired. A listed equivalent a test now kills is « STALE ».

`menu/engine` and `tray/adapters/menu.ahk` left this queue on 31 December: mutation/menu_windows_frame_b (14d2c06aed) measured them at 100 %. Their verdicts here are partial, over the sources before that branch.

## password

Score 100 over 500 mutants, {"killed":474,"equivalent":26}, 0 left out.


## clipboard

Score 100 over 2462 mutants, {"equivalent":83,"killed":2358,"timeout":21}, 0 left out.


## tray

Score 100 over 2190 mutants, {"killed":2092,"equivalent":92,"not judged":3,"timeout":3}, 3 left out.

- not judged: `apps/ergoptia/src/windows/tray/adapters/menu_font.ahk` line 193, occurrence undefined, number: `224` -> `225`, 1 tests not run, in `static SPI_GETNONCLIENTMETRICS := 0x29, METRICS_SIZE := 504, MENU_FONT := 224`
- not judged: `apps/ergoptia/src/windows/tray/adapters/menu_font.ahk` line 268, occurrence undefined, condition: `IsObject(Layout)` -> `(true)`, 29 tests not run, in `if IsObject(Layout)`
- not judged: `apps/ergoptia/src/windows/tray/adapters/menu_font.ahk` line 272, occurrence undefined, assignment: `TypeData := SubMenu + 4 * P` -> `(removed)`, 29 tests not run, in `TypeData := SubMenu + 4 * P`
- STALE equivalent: apps/ergoptia/src/windows/tray/adapters/startup_click.ahk: 0 -> 1

