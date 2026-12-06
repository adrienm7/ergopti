--- tests/unit/dictionary/test_dictionary_contract.lua

--- The shared dictionary layer (autocorrection and completion) answers the
--- vectors every driver reads, against the shipped dictionaries.
local helpers = require("tests.helpers")
require("tests.lua.dictionary.dictionary_contract")(helpers)
