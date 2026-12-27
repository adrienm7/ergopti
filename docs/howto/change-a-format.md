<!-- docs/howto/change-a-format.md -->

# Change a data format

A format is the set of fields that a file of a layout or of a catalog may hold. The
Ergopti layout source has one, and so has every catalog a package ships. Each one has a version in
`manifest/formats.json`, and `manifest/format-shapes.json` records the fields of
that version with the types they hold. A reader and its files do not always
travel together: a published package, an app of last month or a file somebody
kept can meet the other half later. So a format changes by these rules.

## Which change needs what

| Change                                         | What it needs                                   |
| ---------------------------------------------- | ----------------------------------------------- |
| Add a field a reader may ignore                | Record the shape                                |
| Add a field to a `strict` format               | The next version and its migration              |
| Remove or rename a field                       | The next version and its migration              |
| Give a field a new type                        | The next version and its migration              |
| Change what a value means, its unit or default | The next version and its migration              |
| Make a field of every record optional          | The next version, unless every reader allows it |
| Add an entry to a table keyed by data          | Nothing                                         |

The gate sees fields and types. It cannot see a new meaning, nor a field that
some records stopped carrying: those two rows are yours to judge.

## Steps

1. Change the files and their readers in one commit. A reader accepts an unknown
   field without failing, unless its format says that it is strict.
2. A change that breaks a reader raises `version` in `manifest/formats.json`,
   and in the files when the entry has a `field`. Write under `migrations`, by
   the new version, what a reader does with a file of the version before.
3. A format with `user_kept` is one people save and exchange. Its reader keeps
   reading every version it ever wrote: it migrates the document in memory, one
   version at a time, and writes the newest one at the next save. A reader that
   meets a newer version refuses it and says to update the app. It never guesses,
   and never overwrites the file.
4. A catalog of a published package follows the package's own version: a new
   version of the format is a major change of the package
   ([Publish a package](publish-a-package.md)).
5. Record the shape. The command refuses a change that breaks a reader while its
   version has not moved:

   ```sh
   npm run formats:record
   ```

## Add a format

Add an entry to `manifest/formats.json`, then record it. A file no entry covers
turns the gate red. Name in `data_keys` the tables whose keys are data (a
language, an id), so that a new entry is not read as a new field. A file in
another tool's format, or only read by the tests, goes under `unversioned` with
its reason.

## The metrics journal

`data.sql` is the journal each device writes and every other one replays. Its
format, `metrics-journal`, is the raw tables (`events_*`) of the metrics
package's `catalog/common/db/schema.sql`: a row names its columns, and a reader
refuses one it does not know. So the format is `strict`, and any new column is a
new version. `ledger_version` in `ledger_rows.json` states it for the three
systems, and the first line of each ledger carries it.

- A reader asks the header first. It refuses a newer ledger whole, says once in
  the log to update the app, and reads it from its first byte after the update.
- The app that owns a ledger does not write in a newer one: after a return to an
  older app, that device records nothing until the app is updated.
- A new version keeps the replay of every older one. Before its first row of the
  new version, the owner writes the new number over the old one in the header.
  The changed prefix makes every sibling read the ledger again from the start.

The aggregate tables are computed from the raw ones, so they are no part of the
format.

## Check

```sh
npm run test:format-versions
```
