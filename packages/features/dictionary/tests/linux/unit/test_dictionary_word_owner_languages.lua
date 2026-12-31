--- tests/unit/dictionary/test_dictionary_word_owner_languages.lua

--- ==============================================================================
--- MODULE: Owner Of The Word Engine
--- DESCRIPTION:
--- The cases both drivers share, run with this driver's Lua.
--- ==============================================================================

require("tests.lua.dictionary.word_owner_languages_contract").register(require("tests.helpers"),
	require("tests.lua.dictionary.recorder"))
