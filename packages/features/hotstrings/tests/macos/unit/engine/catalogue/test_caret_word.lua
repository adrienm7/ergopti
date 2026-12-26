--- tests/unit/hotstrings/engine/catalogue/test_caret_word.lua

--- ==============================================================================
--- MODULE: Word at the Caret Test (macOS driver)
--- DESCRIPTION:
--- Replays the shared corpus of the word that starts a new hotstring when nothing
--- is selected (_shared/tests/corpus/hotstrings/caret_word_vectors.json).
--- ==============================================================================

require("tests.lua.hotstrings.editor.caret_word_contract").run(require("tests.helpers"))
