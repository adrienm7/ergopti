--- tests/unit/hotstrings/engine/engine/test_collision_priority.lua

--- ==============================================================================
--- MODULE: Hotstring masks and collision priority — Unit Tests (shared engine, Linux)
--- DESCRIPTION:
--- Replays the shared collision_priority_vectors.json corpus through the real
--- engine, applying each result the way the daemon does (ergopti_hotstrings.lua):
--- erase, type, then keep or forget the buffer. The same corpus runs on Windows
--- (test_collision_priority.ahk) and macOS (test_collision_priority.lua).
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("hotstrings.engine.matcher")

--- Reads the shared corpus.
--- @return table corpus
local function load_corpus()
	local path = helpers.driver_root() .. "/../_shared/tests/corpus/hotstrings/collision_priority_vectors.json"
	local file = assert(io.open(path, "rb"))
	local raw = file:read("*a")
	file:close()
	return assert(require("core.text.engine.json").decode(raw), "collision_priority_vectors.json must be valid JSON")
end

--- Whether a typed character is an end character in this corpus.
--- @param ch string One character.
--- @return boolean
local function is_end_char(ch)
	return ch == " " or ch == "\t" or ch == "\n"
end

-- One UTF-8 codepoint: the engine counts its erasures in codepoints, so the
-- screen holds one per slot (« arrête » holds a two-byte ê).
local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"

--- Types a vector into a fresh engine holding its rules.
--- @param vector table One corpus vector.
--- @return string screen What the application shows.
local function replay(vector)
	local mappings = {}
	for _, rule in ipairs(vector.rules) do
		mappings[#mappings + 1] = {
			trigger                  = rule.trigger,
			replacement              = rule.replacement,
			auto_expand              = rule.auto == true,
			is_word                  = rule.word_start == true,
			priority                 = rule.priority,
			final_result             = rule.final_result == true,
			is_case_sensitive        = rule.case_sensitive == true,
			is_case_sensitive_strict = rule.case_sensitive == true,
		}
	end
	local engine = Engine.new()
	engine:load_mappings(mappings)
	engine:reset(vector.start_unknown ~= true)
	local screen = {}
	for ch in vector.typed:gmatch(CODEPOINT) do
		screen[#screen + 1] = ch
		local result = engine:on_char(ch, { is_terminator = is_end_char(ch), cascade_max_arrows = vector.max_arrows })
		if result then
			for _ = 1, result.backspace_count do table.remove(screen) end
			for out in result.replacement:gmatch(CODEPOINT) do screen[#screen + 1] = out end
			if result.replay_terminator then screen[#screen + 1] = result.replay_terminator end
			if result.final_result then engine:reset() else engine:apply_expansion(result) end
		end
	end
	return table.concat(screen)
end

local CORPUS = load_corpus()

helpers.describe("shared engine: the shared collision_priority_vectors.json corpus", function()
	helpers.it("the corpus holds vectors (hotstring-collision-priority)", function()
		helpers.assert_true(#CORPUS.vectors >= 10, "collision_priority_vectors.json must hold its vectors")
	end)

	for _, vector in ipairs(CORPUS.vectors) do
		helpers.it(vector.id .. " (hotstring-collision-priority)", function()
			helpers.assert_eq(replay(vector), vector.expect_screen, vector.description)
		end)
	end
end)
