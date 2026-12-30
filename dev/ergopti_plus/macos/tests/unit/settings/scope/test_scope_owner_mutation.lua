--- tests/unit/settings/scope/test_scope_owner_mutation.lua

--- The scope-field protocol, clause by clause.
local helpers = require("tests.helpers")
require("tests.lua.settings_scope.scope_owner.scope_owner_declaration_mutation_contract")(helpers)
require("tests.lua.settings_scope.scope_owner.scope_owner_admission_mutation_contract")(helpers)
require("tests.lua.settings_scope.scope_owner.scope_owner_receipts_mutation_contract")(helpers)
