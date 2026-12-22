--- tests/unit/shortcuts/engine/sequences/test_sequences_contract.lua

--- Replays the shared double-tap, chord-sequence and multi-tap contract
--- through the macOS gate.
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

--- Reads one checked-in corpus below the shared tree.
--- @param relative string Path below the shared tree.
--- @return table decoded JSON data.
local function read_shared(relative)
	local path = helpers.driver_root() .. "/../_shared/" .. relative
	local file = assert(io.open(path, "rb"))
	local raw = file:read("*a")
	file:close()
	return Json.decode(raw)
end

require("tests.lua.shortcuts.sequences_contract")(helpers, {
	Grammar = require("shortcuts.engine.sequences.grammar"),
	Engine = require("shortcuts.engine.sequences.engine"),
	MultiTap = require("keyboard.engine.multi_tap"),
	Config = require("shortcuts.engine.sequences.config"),
}, {
	driver = "macos",
	corpus = read_shared("tests/corpus/shortcuts/sequence_vectors.json"),
	multi_tap = read_shared("tests/corpus/keyboard/multi_tap_vectors.json"),
})

require("tests.lua.shortcuts.sequence_session_contract")(helpers, require("shortcuts.engine.sequences.session"))

require("tests.lua.shortcuts.sequence_editor_contract")(helpers, require("shortcuts.engine.sequences.editor"), {
	corpus = read_shared("tests/corpus/shortcuts/sequence_editor_vectors.json"),
	driver = "macos",
	is_null = function(value) return type(value) ~= "string" end,
})
