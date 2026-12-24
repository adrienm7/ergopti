--- tests/unit/settings/migration/test_unused_keys_root_and_array.lua

--- One cleanup removes an unread root and an unread table array together.
local helpers = require("tests.helpers")
require("tests.lua.settings_unused_keys.root_and_array_contract")(helpers)
