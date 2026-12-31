# Logs of the phone keyboards

A phone keyboard keeps two logs, in its own folder, that no backup carries. Nothing leaves the phone until the user
sends them. The numbers below live in `catalog/common/tuning.json` (`logs`), and
`tests/common/unit/log_vectors.json` holds what every system must answer.

|                | Plain log                                                  | Detailed logs                                     |
| -------------- | ---------------------------------------------------------- | ------------------------------------------------- |
| When           | Always                                                     | Once turned on, for 7 days, then they stop alone  |
| Holds          | Starts, updates, ends of a process, errors, unusual states | Also each touch, what it wrote and what was shown |
| Typed text     | Never                                                      | Yes, outside private fields                       |
| Size at most   | 2 MB                                                       | 12 MB                                             |
| Kept for       | 14 days                                                    | 14 days                                           |
| Name of a file | `log-2026-12-31-001.jsonl.gz`                              | `trace-2026-12-31-001.jsonl.gz`                   |

The lines of the plain log are those of the computers: same levels, same pairs, same lines held back
(`{ergoptia.common}/core/logger/data/SPEC.md`). An exception tells its class and where it happened; its message may
hold a word of the user, so it goes to the phone's own log alone.

## What is never kept

- A field of a password, of a code, of an e-mail address, of a web address or of digits, one that asks a keyboard not
  to learn, and every field while the private mode is on.
- A field that says it takes the name or the address of somebody; on iOS, also the number of a card.
- What is typed in the keyboard's own pages and searches.
- The text of a hotstring, of a copy, of a dictation or of an address that the keyboard wrote: only its length.
- The names of the contacts, and the name of a layout made by the user.

## How the logs leave an iPhone

Without full access, iOS lets a keyboard write in its own folder alone, which the app cannot read. The app asks for the
logs with a random code, that it writes in the folder both read and in one of its fields. The keyboard, once shown over
that field, compares the two and types its logs there: pieces of 6 KB with their checksum, which the app takes before
they are displayed (`Parcel.swift`). Another app never knows the code, so it gets nothing. The code stands for ten
minutes, and full access changes nothing. An installation whose signature gives no common folder cannot hand its logs.

The app keeps a plain log too, added at the end of the file. iOS never tells a keyboard why it ended it: a mark left while
the keys are on the screen tells the next start that the last one ended under them.

## The file

`Ergopti-logs_….jsonl.gz` holds one line of JSON each, compressed. Each batch is a gzip member, so a process that ends
loses its last batch alone. `k` says the kind of a line. Times named `ms` are milliseconds of the phone's clock, which
stops while it sleeps; `session` ties them to the calendar. Times named `us` are microseconds.

| Kind      | Fields                                                                                                                                       |
| --------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `header`  | `format`, `made`, `system`, `release`, `version`, `device`, `screen`, and the `settings` that were changed                                   |
| `log`     | `line`: a line of the plain log                                                                                                              |
| `phase`   | A step of the opening: its `name`, when it began (`from`), how long it took (`us`)                                                           |
| `session` | A field begins: `ms`, the same moment `at`, `run`, new when touches count from one again, what the `field` takes and what `enter` does there |
| `board`   | Its number, its `id` (layout, mode, hand), its `frame` and its `keys` (code, sign, left, top, width, height)                                 |
| `touch`   | `n`, landing, lifting, `late`, `board`, `key`, `level`, `did`, `us` (the text, then the words), `path`, `near`                               |
| `write`   | What was written: the `touch`, `by` what, how many characters it replaced (`gone`), its `word`, its `text` or `length`                       |
| `offer`   | The words shown, each with its kind and its score                                                                                            |
| `mend`    | A correction: what was `typed`, what it became (`good`)                                                                                      |
| `refuse`  | A correction the user took back                                                                                                              |
| `erase`   | A Backspace that erased, and the `word` it erased in                                                                                         |
| `frames`  | Frames drawn, the slow ones, the mean and the worst; on iOS, the time of our drawing alone                                                   |
| `memory`  | Kilobytes in use                                                                                                                             |

`frame` is the width and the height of the keyboard, where its keys begin, and the width and the height of one key; the
places of `keys` are in keys and rows. A point of a `path` is the time since the landing, x, y, the pressure and the size
of the finger. `near` gives the likeliest keys, each with its share of the chances. A touch is written when the finger
lifts, so after what it wrote. A change of the meaning of a field changes `format`.

A `word` is a number: what is typed again in the place of a letter erased has the one of the first touch. It follows the
text as it is written, so it knows nothing of a cursor moved meanwhile. `field` says text, message, subject, web, filter
or search, from the flags of the field alone: neither its application nor its name is kept.

## Reading it

```sh
node tools/diagnostics/phone-trace-report.cjs Ergopti-logs_….jsonl.gz --languages=fr,en
```

It tells the times by day and the slowest cases, how many mistakes for 100 characters, which key was hit for which, where
fingers fall by hand and by key, the corrections kept and refused, and the words no dictionary knows. `--no-words` leaves
every word out of it. `--html=PAGE.html` writes it as a page for a browser, anywhere but in this repository.

The key a finger aimed at is not in the file: `tools/lib/phone-trace.cjs` finds it from what followed, a letter typed
again after Backspace or a correction that was kept. A key farther than 1.6 keys, two letters swapped or a letter
missing are no slip of a finger.
