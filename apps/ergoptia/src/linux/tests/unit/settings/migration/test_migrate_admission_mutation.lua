--- tests/unit/settings/migration/test_migrate_admission_mutation.lua

--- Only the native owner of the boot may read or write the configuration it versioned.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.migrate_admission_mutation_contract")(helpers, "linux")
