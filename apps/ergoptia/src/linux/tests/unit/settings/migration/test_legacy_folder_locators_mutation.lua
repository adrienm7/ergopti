--- tests/unit/settings/migration/test_legacy_folder_locators_mutation.lua

--- The locators that name a moved legacy folder follow it, or the folder comes back.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.legacy_folder_locators.text_mutation_contract")(helpers)
require("tests.lua.settings_migration.legacy_folder_locators.moves_mutation_contract")(helpers)
