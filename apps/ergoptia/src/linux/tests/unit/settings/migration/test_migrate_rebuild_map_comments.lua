--- tests/unit/settings/migration/test_migrate_rebuild_map_comments.lua

--- A rebuilt map drops the comments its one line cannot hold.
local helpers = require("tests.helpers")
require("tests.lua.settings_migration.migrate_rebuild_map_comments_contract")(helpers)
