--- tests/unit/settings/migration/test_migrate_chord_mutation.lua

--- A legacy chord moves to its slot only when every choice is recognised.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.migrate_chord_mutation_contract")(helpers)
