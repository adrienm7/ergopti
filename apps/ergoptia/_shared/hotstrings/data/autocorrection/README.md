<!-- _shared/hotstrings/data/autocorrection/README.md -->

# Common autocorrection classification

`common_autocorrection_sections.json` is the reviewed assignment of the 140
common rules captured before any split to the taxonomy the maintainer settled
on 2026-12-04. Each captured trigger has exactly one home: one of the eight
neutral sections of `catalogue/autocorrection.toml` (`sections`, in menu
order), or a French section it moved to (`moved`: the French initialisms
went to `french_autocorrection.acronyms`, `vendome` to
`french_autocorrection.proper_names`). The shipped files may hold rules added
since the capture; the assignment only pins the captured ones.

The independent reference is
`_shared/tests/corpus/hotstrings/common_autocorrection_entries.json`. It was
captured once from the unchanged legacy source before any split. Its source
commit and digest record that capture. It preserves all 140 triggers, outputs,
flags, original ordinals, metadata, section identity and the common priority
tier. It is not a generated artifact: never refresh its expectations from a
reclassified source. The suites of the three drivers and
`tools/test/test-hotstring-language-packs.cjs` check that every captured rule
ships in its assigned section with its captured output and flags; a deliberate
change to one of them requires an explicit review of its reference entry.

`common_autocorrection_migration.toml` fans a legacy `autocorrection.caps`
override (delay, colour, tooltip, priority) out to every current neutral
section, an explicit choice in a current section winning. The sections are
sorted alphabetically inside each file, not in the capture's interleaved
order: the neutral triggers are unique, so registration order decides no
collision between them.
