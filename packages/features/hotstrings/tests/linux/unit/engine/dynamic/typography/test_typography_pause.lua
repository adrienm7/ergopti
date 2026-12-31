--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_pause.lua

--- ==============================================================================
--- MODULE: Typography After a Pause and a Correction (Linux)
--- DESCRIPTION:
--- Replays the shared typography_pause.cases.json through Main's actual
--- character and control callbacks, over the real hotstring engine, word-reset
--- rules and typography layer. Only the output device and the metrics are
--- doubles.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.typography_world")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")

local CASES = "tests/corpus/hotstrings/typography_pause.cases.json"
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

--- What each command character of the table does.
local COMMANDS = { ["⏸"] = "pause", ["⌫"] = "backspace", ["⌖"] = "click", ["←"] = "arrow", ["⧉"] = "window", ["⌘"] = "shortcut" }

local function mappings_of(case)
	local mappings = {}
	for _, entry in ipairs(case.hotstrings or {}) do
		mappings[#mappings + 1] = { trigger = entry.trigger, replacement = entry.replacement, auto_expand = true }
	end
	return mappings
end

--- What the application shows once the keys of a case are typed.
local function screen_of(case)
	local world = World.new({ mappings = mappings_of(case), arrow_resets_word = case.arrow_resets_word })
	local ok, failure = pcall(function()
		for char in case.keys:gmatch(CODEPOINT) do
			local command = COMMANDS[char]
			if command then world[command]() else world.type(char) end
		end
	end)
	world.close()
	if not ok then error(failure, 0) end
	return world.state.screen
end

helpers.describe("typography after a pause: the shared table", function()
	local handle = assert(io.open(Paths.shared(CASES), "rb"))
	local corpus = assert(Json.decode(handle:read("*a")))
	handle:close()
	assert(#corpus.cases > 0, "the table must not be empty")

	for _, case in ipairs(corpus.cases) do
		helpers.it(case.id, function() helpers.assert_eq(screen_of(case), case.screen) end)
	end
end)
