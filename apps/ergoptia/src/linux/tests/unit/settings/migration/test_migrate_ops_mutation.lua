--- tests/unit/settings/migration/test_migrate_ops_mutation.lua

--- Each migration op gives the exact document it promises, or refuses.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.migrate_ops.migrate_ops_mutation_contract")(helpers)
