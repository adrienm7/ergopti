--- tests/unit/settings/migration/test_unused_keys_detection_mutation.lua

--- The cleanup offers exactly the entries no reader consumes.
local helpers = require("tests.helpers")
require("tests.lua.settings_unused_keys.detection_mutation_contract")(helpers)
