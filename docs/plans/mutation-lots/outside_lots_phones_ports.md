# Mutation lot: outside_lots_phones_ports

The builds and generators of the phones, and the port contracts: parts C and G of the list of
[outside_lots_web_tools](outside_lots_web_tools.md) (branch `mutation/outside_lots_web_tools`). Branch
`mutation/outside_lots_phones_ports`, from `dev` `d7adde559a`. Tests: Node and Python. Rules: [README.md](README.md).

## Result

30 December 2026, 20:50 (Paris). Every mutant of the lot is killed by a test, or listed with its own reason: 0 alive.

| Part                        | Files | Mutants | Killed | Invalid | Equivalent |
| --------------------------- | ----: | ------: | -----: | ------: | ---------: |
| C. Phone builds, generators |    34 |   5,747 |  5,675 |       2 |         70 |
| G. Port contracts           |    21 |   1,699 |  1,699 |       0 |          0 |

« Killed » includes 12 that ran out of time. The equivalents name one mutant each; a second reader
tried to refute them: three fell, and a test kills each.
This branch holds, byte for byte, the tests `coverage-js-python` has for these files. With them and those of `dev`, 1,378 of
the 5,073 mutants of thirty files of part C were alive.

What survived first, and mattered most: `build-bundle.cjs`, which makes the bundle Google Play gives every phone (174 of its
185 mutants), `run-tests.cjs`, which says whether a keyboard is published (123), and the tools that type on a real
Android (`type-on-systems.cjs`, `type-with-keyboard.cjs`, 240): the scripted phone of their tests took any command at
any moment, and wrote whatever a line wanted.

## What the tests hold now

- **The phone needs its time** (`lib/phone_in_time.js`): a key struck too early is lost, a turn asked twice at once is
  forgotten, a keyboard that just came still moves. A typist (`lib/phone_typist.js`) reads the keys themselves.
- **The ports.** Each contract and each vector has its digest in `tools/test/port_vector_digests.json`. The tests of the
  three drivers replay the vectors by copies written by hand, which stayed green when a vector changed; it now names
  itself. This says that a vector changed, not that it is right: that is the work of the adapters' own tests.
- **The trainer of the next word** runs over `tools/build/tiny_torch.py`, a few operations on lists. The same tests pass
  over torch 2.16.0 (`NEXT_WORD_TORCH=real`), tried once here; no suite has it.

## Not measured: thrown away with the engines

They only feed the tap-hold engine of Java, which moves to the Rust core after 2.0 (`TODO.md`, « After 2.0 »).

- `tools/build/gen-tap-hold-android-data.cjs` (152 mutants): the data the Java engine decides with.
- `apps/ergoptia/src/android/tools/tap-hold-cases.mjs` (29): the cases its Java test replays.

The others outlive the move: they pack, sign, start or measure the application, or write data the core will read.
Every file is called by a command, a workflow or a page of the repository: none is a candidate for removal.

## Command

```sh
node tools/mutation/run.cjs tools/mutation/modules/outside_lots_phones_ports.mutation.json --check-equivalents \
  --report=<file outside the checkout>
```

`test-android-app.cjs`, `test-ios-app.cjs` and two checks of the Android build are left out of the configuration: they
take 4 to 16 s for each mutant, and nothing here needs them.

## To try on a real machine

Nobody tried this; every phone, simulator and store here is scripted.

- A run of `android-emulator.yml`: the seven tools that type or measure on Android stay green.
- On a Mac: `node tools/build/ios.cjs simulator` makes, tries and deletes both devices.
