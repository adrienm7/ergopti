--- tests/unit/settings/migration/test_unused_keys_emptied_bom.lua

--- A cleanup that empties the file keeps its byte-order mark.
local helpers = require("tests.helpers")
require("tests.lua.settings_unused_keys.emptied_bom_contract")(helpers)
