--- tests/unit/dictionary/test_dictionary_engine_mutation.lua

--- The shared corrections and completions answer the shared contract over
--- small synthetic dictionaries.
local helpers = require("tests.helpers")
require("tests.lua.dictionary.engine_mutation_contract")(helpers)
require("tests.lua.dictionary.engine_decisions_mutation_contract")(helpers)
