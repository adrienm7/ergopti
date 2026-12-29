# Mutation lot metrics-windows-reader: handover

Branch `mutation/metrics-windows-reader-fin`. Scope:
`packages/services/metrics/src/windows/engine/reader`, cut out of
[metrics-windows](metrics-windows.md), whose decisions and pitfalls hold here too.
Lane `windows`, configuration
`tools/mutation/modules/metrics-windows-reader.mutation.json`.

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-reader.mutation.json \
	--file='**/engine/reader/<file>.ahk' --workers=4 --rejudge-unnamed --report=<outside the checkout>
```

The final run of a file adds `--check-equivalents` and takes no `--mutant-budget`.

## State

7,300 mutants in 10 files. The measurement of the files on their present text is under way.
