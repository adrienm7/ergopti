--- tests/unit/settings/migration/test_legacy_folder_rollback.lua

--- A legacy folder that must go back finds its former parent again.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.legacy_folder_rollback_contract")(helpers)
