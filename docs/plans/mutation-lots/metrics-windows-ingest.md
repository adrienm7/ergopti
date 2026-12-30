# Mutation lot metrics-windows-ingest

Branch `mutation/metrics-windows-ingest-fin`, started from `5897300d6d` of
[metrics-windows-rest](metrics-windows-rest.md), whose configuration now leaves these five files out.
Lane `windows`, configuration `tools/mutation/modules/metrics-windows-ingest.mutation.json`.

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-ingest.mutation.json --check-equivalents --rejudge-unnamed --workers=4 --report=<json outside the checkout>
```

## Scores

Measured on 30 December with the command above, preceded by `node -r <outside the checkout>/no-batch.cjs`:
100.00 % over 1,281 of 1,281 mutants, no stale entry. Killed over all but the equivalent ones.

| File under `{metrics}/src/windows/engine` | Score    | Killed | Equivalent | Survived |
| ----------------------------------------- | -------- | ------ | ---------- | -------- |
| `capture/password.ahk`                    | 100.00 % | 474    | 26         | 0        |
| `journal/ingest.ahk`                      | 100.00 % | 567    | 5          | 0        |
| `journal/ledger_version.ahk`              | 100.00 % | 27     | 2          | 0        |
| `local_time.ahk`                          | 100.00 % | 131    | 2          | 0        |
| `json.ahk`                                | 100.00 % | 47     | 0          | 0        |

## What was done

- The first run left 15 survivors out of 1,287. Five are killed by `test_ingest_leftovers.ahk` and
  `test_timestamp_edges.ahk`: a copy of typed characters held by another program was not checked to be
  told to the caller, a journal line without a row could add an empty batch to `data.sql` and be read again,
  and a minute past the end of its hour could pass for a time.
- Two showed two branches of `json.ahk` that did the same thing; one loop does it now.
- Eight have a reason each, read by a second reader asked to refute them. The one about the seconds of a
  stamp holds for the documented fourteen digits, which every caller passes.
- No bug of the driver was found in these files.

## To try on a real Windows computer

The tests run under Wine. These parts meet the real system only through doubles or Wine's own version:

1. **Password in a browser.** Type a rare word in the password field of Edge, Chrome and Firefox, then in an
   ordinary field of the same page. Expected: the first word is nowhere in `today.log` or `data.sql`, the
   second is counted after a short moment.
2. **Password in a Windows dialog.** The same in a credential window and in a WPF or UWP application.
3. **Same window, other field.** Go from the user name to the password with Tab and type at once. Expected: no
   character of the password is kept.
4. **History held.** Hold `data.sql` in a program that locks it, type, free it. Expected: an error in the log,
   then every event stored once.
5. **Change of time.** Type before and after the change to summer or winter time. Expected: each row keeps the
   offset of its own moment.

## Pitfalls

- `static`, `global` and default values are read once, so a batch cannot judge them: about eighty mutants are
  judged alone at the end. With an empty cache the last batch holds one core for long; stop it, then start again
  with `no-batch.cjs` of the branch `coordination`: four are judged side by side.
- About thirty test files are red under Wine without any mutant, and judge nothing.
