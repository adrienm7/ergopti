--- tests/unit/settings/migration/test_outdated_mutation.lua

--- Each outdated configuration entry is reported with its exact warning.
local helpers = require("tests.helpers")
require("tests.lua.settings_documents.outdated_mutation_contract")(helpers)
