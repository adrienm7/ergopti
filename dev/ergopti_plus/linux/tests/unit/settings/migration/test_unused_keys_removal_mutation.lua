--- tests/unit/settings/migration/test_unused_keys_removal_mutation.lua

--- The cleanup cuts exactly the selected bytes of hand-written sources.
local helpers = require("tests.helpers")
require("tests.lua.settings_unused_keys.removal_mutation_contract")(helpers)
