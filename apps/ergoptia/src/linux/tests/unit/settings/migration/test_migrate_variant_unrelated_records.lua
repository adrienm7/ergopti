--- tests/unit/settings/migration/test_migrate_variant_unrelated_records.lua

--- The variant migration ignores the records of other tables.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.migrate_variant_unrelated_records_contract")(helpers)
