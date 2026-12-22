--- tests/unit/hotstrings/engine/catalogue/test_typed_word.lua

--- ==============================================================================
--- MODULE: Last Word Typed Test (Linux driver)
--- DESCRIPTION:
--- Replays the shared corpus of the last word typed, which starts a new hotstring
--- when nothing is selected and no word is at the caret
--- (_shared/tests/corpus/hotstrings/typed_word_vectors.json).
--- ==============================================================================

require("tests.lua.hotstrings.editor.typed_word_contract").run(require("tests.helpers"))
