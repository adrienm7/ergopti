--- tests/unit/settings/migration/test_migrate_render_mutation.lua

--- A migration rewrites only what changed, byte for byte.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.migrate_render_mutation_contract")(helpers)
