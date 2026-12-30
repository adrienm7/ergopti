# Mutation lot metrics-windows-system

Branch `mutation/metrics-windows-system-fin`. Scope: `packages/services/metrics/src/windows/engine/apps`
and `engine/system`, fourteen files of the lot [metrics-windows-rest](metrics-windows-rest.md), whose
configuration they keep. Lane `windows`, under Wine.

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-rest.mutation.json --file=<file> --check-equivalents --rejudge-unnamed --workers=4 --report=<json outside the checkout>
```

## Finished on 30 December

Every file is at 100 %: 4,314 mutants, 4,153 killed, 25 stopped by the time limit, 134 equivalent,
2 invalid. Each figure is that of the file's last run; no file changed after its own,
later commits only added tests and entries for others.

| File                         | Mutants | Killed | Timeout | Equivalent | Invalid | Score |
| ---------------------------- | ------: | -----: | ------: | ---------: | ------: | ----: |
| `apps/categories.ahk`        |     556 |    524 |       7 |         25 |       0 | 100 % |
| `apps/editor.ahk`            |     555 |    534 |       0 |         21 |       0 | 100 % |
| `apps/category_edits.ahk`    |     338 |    334 |       0 |          4 |       0 | 100 % |
| `apps/category_store.ahk`    |     283 |    280 |       0 |          3 |       0 | 100 % |
| `system/watchers.ahk`        |     755 |    712 |       0 |         43 |       0 | 100 % |
| `system/window_topology.ahk` |     418 |    413 |       0 |          5 |       0 | 100 % |
| `system/network.ahk`         |     376 |    371 |       0 |          5 |       0 | 100 % |
| `system/session_events.ahk`  |     295 |    281 |       7 |          7 |       0 | 100 % |
| `system/event_owner.ahk`     |     260 |    239 |      11 |          8 |       2 | 100 % |
| `system/shutdown.ahk`        |     213 |    203 |       0 |         10 |       0 | 100 % |
| `system/events.ahk`          |     111 |    111 |       0 |          0 |       0 | 100 % |
| `system/intervals.ahk`       |      93 |     93 |       0 |          0 |       0 | 100 % |
| `system/health.ahk`          |      34 |     31 |       0 |          3 |       0 | 100 % |
| `system/virtual_desktop.ahk` |      27 |     27 |       0 |          0 |       0 | 100 % |

Every new equivalent names one mutant and was read by a second reader who tried to refute it.
`test_klr_rebuild_publication.ahk` fails here without any mutant, so the tool lets it judge
nothing: no kill of this lot rests on it.

## Fixed

- `watchers.ahk`: closing a session retried a refused write; when a key pressed in between had
  already closed it, the retry closed a session without its times and raised an error. It now
  leaves the session alone. Windows only: nothing interrupts the Lua of the other two systems there.

## Seen, not changed

- `network.ahk` (its header and the note on its constants) and `network_transitions.lua` still say that
  Windows looks a name up; no Windows code reads `KLNetConst.NCSI_HOST`.
- `removeDeadSessions` (`tools/test/lib/wine-host.cjs`) stops with EACCES when an interrupted run left a
  folder a test had closed for writing; every later run fails until the folder is removed by hand.

## To try on a real machine

Nothing here ran on a real Windows. Worth one try each: lock and unlock, then sleep and wake, and
read the times in the metrics; type at the very moment an idle session closes, and look for an
error in the log; pause Ergopti while the session is locked, unlock, resume, and see no lock time
counted across the pause.
