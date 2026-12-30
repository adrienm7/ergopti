--- tests/unit/settings/migration/test_unused_keys_implied_parent.lua

--- The cleanup removes a table array whose parent no header declares.
local helpers = require("tests.helpers")
require("tests.lua.settings_unused_keys.implied_parent_contract")(helpers)
