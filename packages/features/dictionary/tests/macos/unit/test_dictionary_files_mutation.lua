--- tests/unit/dictionary/test_dictionary_files_mutation.lua

--- The charset, dictionary and neighbour file readers answer the shared
--- contract over small synthetic files.
local helpers = require("tests.helpers")
require("tests.lua.dictionary.files_mutation_contract")(helpers)
