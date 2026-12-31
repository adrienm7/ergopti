--- tests/unit/dictionary/test_word_owner_models.lua

--- The word engine reads the next-word models kept, one after the other, and the sentence typed on a turn of its own.
local helpers = require("tests.helpers")
require("tests.lua.dictionary.word_owner_models_contract")(helpers)
