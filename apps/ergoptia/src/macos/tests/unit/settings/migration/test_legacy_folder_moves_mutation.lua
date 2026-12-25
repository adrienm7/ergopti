--- tests/unit/settings/migration/test_legacy_folder_moves_mutation.lua

--- Refused, raced and backed-up legacy folder moves lose nothing and say what stayed.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.legacy_folder_moves_mutation_contract")(helpers)
