--- tests/unit/settings/migration/test_obsolete_parents_mutation.lua

--- Obsolete assignment parents refuse every operation but a neutral deletion.
local helpers = require("tests.helpers")
require("tests.lua.settings_documents.obsolete_parents_mutation_contract")(helpers)
