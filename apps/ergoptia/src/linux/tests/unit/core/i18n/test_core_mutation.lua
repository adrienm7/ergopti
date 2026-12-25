--- tests/unit/core/i18n/test_core_mutation.lua

local helpers = require("tests.helpers")
require("tests.lua.i18n.core_lookup_mutation_contract")(helpers)
require("tests.lua.i18n.core_cache_mutation_contract")(helpers)
require("tests.lua.i18n.core_loading_mutation_contract")(helpers)
