--- _shared/tests/lua/shortcuts/sequences_suite.lua

--- Replays every shared contract of the shortcut sequences (ADR 013) through a
--- driver's unit gate: the grammar, check and engine corpus, the multi-tap
--- corpus, the session, the release of two modifiers, the editor's
--- conversations and the listing.
local Json = require("core.text.engine.json")

--- Reads one checked-in corpus below the shared tree.
--- @param relative string Path below the shared tree.
--- @return table decoded JSON data.
local function read_shared(helpers, relative)
	local path = helpers.driver_root() .. "/../_shared/" .. relative
	local file = assert(io.open(path, "rb"))
	local raw = file:read("*a")
	file:close()
	return Json.decode(raw)
end

--- @param helpers table Actual driver assertion helpers.
--- @param driver string "macos" or "linux".
return function(helpers, driver)
	require("tests.lua.shortcuts.sequences_contract")(helpers, {
		Grammar = require("shortcuts.engine.sequences.grammar"),
		Engine = require("shortcuts.engine.sequences.engine"),
		MultiTap = require("keyboard.engine.multi_tap"),
		Config = require("shortcuts.engine.sequences.config"),
	}, {
		driver = driver,
		corpus = read_shared(helpers, "tests/corpus/shortcuts/sequence_vectors.json"),
		multi_tap = read_shared(helpers, "tests/corpus/keyboard/multi_tap_vectors.json"),
	})

	local harness = require("tests.lua.shortcuts.sequence_session_contract")(helpers, require("shortcuts.engine.sequences.session"))
	require("tests.lua.shortcuts.release_chord_contract")(helpers,
		read_shared(helpers, "tests/corpus/shortcuts/release_chord_vectors.json"), harness)

	require("tests.lua.shortcuts.sequence_editor_contract")(helpers, require("shortcuts.engine.sequences.editor"), {
		corpus = read_shared(helpers, "tests/corpus/shortcuts/sequence_editor_vectors.json"),
		driver = driver,
		is_null = function(value) return type(value) ~= "string" end,
	})
	require("tests.lua.shortcuts.sequence_listing_contract")(helpers, require("shortcuts.engine.sequences.listing"), {
		corpus = read_shared(helpers, "tests/corpus/shortcuts/sequence_listing_vectors.json"), driver = driver,
	})
end
