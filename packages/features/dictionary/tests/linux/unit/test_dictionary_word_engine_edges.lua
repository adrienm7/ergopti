--- tests/unit/dictionary/test_dictionary_word_engine_edges.lua

--- The word engine shared with the phones answers its shared edge cases under
--- this driver's Lua.
local helpers = require("tests.helpers")
require("tests.lua.dictionary.learned_words_contract")(helpers)
require("tests.lua.dictionary.words_unpack_contract")(helpers)
require("tests.lua.dictionary.words_data_contract")(helpers)
