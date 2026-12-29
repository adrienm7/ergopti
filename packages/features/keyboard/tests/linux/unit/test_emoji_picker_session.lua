--- tests/unit/keyboard/test_emoji_picker_session.lua

--- ==============================================================================
--- MODULE: Emoji Picker Session Test (Linux driver)
--- DESCRIPTION:
--- Holds the Linux host of the emoji picker to the page contract the drivers share
--- (_shared/tests/lua/keyboard/emoji_picker_session_contract.lua).
--- ==============================================================================

require("tests.lua.keyboard.emoji_picker_session_contract").register(require("tests.helpers"),
	require("core.fs.engine.paths").shared("tests/corpus/emoji_picker/session_vectors.json"))
