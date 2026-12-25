--- tests/unit/settings/scope/test_scope_participants_mutation.lua

--- The synchronous participant and the fenced transaction, step by step.
local helpers = require("tests.helpers")
require("tests.lua.settings_scope.participants.synchronous_mutation_contract")(helpers)
require("tests.lua.settings_scope.participants.fenced_mutation_contract")(helpers)
