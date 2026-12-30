--- tests/unit/settings/migration/test_migrate_boot_mutation.lua

--- The boot migration backs up, publishes and refuses exactly as reported.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.boot_run.versioning_mutation_contract")(helpers)
require("tests.lua.settings_migration.boot_run.refusal_mutation_contract")(helpers)
require("tests.lua.settings_migration.boot_run.companion_mutation_contract")(helpers)
