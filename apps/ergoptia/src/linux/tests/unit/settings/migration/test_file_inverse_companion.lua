--- tests/unit/settings/migration/test_file_inverse_companion.lua

--- Undoing a save of two files puts both back, and keeps what others saved since.
local helpers = require("tests.helpers")
require("tests.lua.settings_documents.file_inverse_companion_contract")(helpers)
