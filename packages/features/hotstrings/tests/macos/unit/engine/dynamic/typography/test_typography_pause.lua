--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_pause.lua

--- ==============================================================================
--- MODULE: Typography After a Pause and a Correction (macOS)
--- DESCRIPTION:
--- Replays the shared typography_pause.cases.json through the real keymap
--- eventtap and the real typography layer.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_screen = require("tests.support.hotstrings.typography_screen").with
local Json = require("core.text.engine.json")

local CASES = "/../common/tests/corpus/hotstrings/typography_pause.cases.json"
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

--- What each command character of the table does.
local COMMANDS = { ["⏸"] = "pause", ["⌫"] = "backspace", ["⌖"] = "click", ["←"] = "arrow", ["⧉"] = "window", ["⌘"] = "shortcut" }

--- What the application shows once the keys of a case are typed.
local function screen_of(case)
	local shown
	with_screen({}, function(screen)
		for _, entry in ipairs(case.hotstrings or {}) do
			screen.keymap.add(entry.trigger, entry.replacement, { auto_expand = true })
		end
		screen.keymap.sort_mappings()
		if case.arrow_resets_word ~= nil then screen.keymap.set_arrow_resets_word(case.arrow_resets_word) end
		for char in case.keys:gmatch(CODEPOINT) do
			local command = COMMANDS[char]
			if command then screen[command]() else screen.type(char) end
		end
		shown = screen.type("")
	end)
	return shown
end

helpers.describe("typography after a pause: the shared table", function()
	local handle = assert(io.open(helpers.driver_root() .. CASES, "rb"))
	local corpus = assert(Json.decode(handle:read("*a")))
	handle:close()
	assert(#corpus.cases > 0, "the table must not be empty")

	for _, case in ipairs(corpus.cases) do
		helpers.it(case.id, function() helpers.assert_eq(screen_of(case), case.screen) end)
	end
end)
