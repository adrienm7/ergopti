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
local BACKSPACE = "\8"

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
			action                   = rule.action,
			erase_trigger            = rule.erase_trigger,
		}
	end
	local engine = Engine.new()
	engine:load_mappings(mappings)
	engine:reset(vector.start_unknown ~= true)
	local screen = {}
	local function show(text)
		for ch in text:gmatch(CODEPOINT) do screen[#screen + 1] = ch end
	end
	local function press(ch)
		if ch == BACKSPACE then
			table.remove(screen)
			engine:backspace()
			return
		end
		show(ch)
		-- What the bubble says before the key: the longer hotstring that `ch`, as the
		-- magic key or an end character, completes over a shorter one's text.
		local rows, over = engine:candidates(nil, ch)
		local offered = nil
		for index = over, 1, -1 do
			if rows[index].by_magic or is_end_char(ch) then offered = rows[index].trigger end
		end
		local result = engine:on_char(ch, { is_terminator = is_end_char(ch), cascade_max_arrows = vector.max_arrows })
		-- A word to protect has no row: its letters only come back.
		local taken = result and result.typed_over and not result.no_undo and result.trigger or nil
		helpers.assert_eq(offered, taken, "the preview must agree with the key")
		if result then
			for _ = 1, result.backspace_count do table.remove(screen) end
			show(result.replacement .. (result.replay_terminator or ""))
			engine:apply_expansion(result)
			-- The daemon drops the buffer once an action ran (commit_followup.lua).
			if result.action then
				show("⟦run⟧")
				engine:reset(false)
			end
			if result.final_result then engine:forget_final_output() end
		end
	end
	for ch in vector.typed:gmatch(CODEPOINT) do press(ch) end
	return table.concat(screen)
end

helpers.describe("shared engine: the undo of a longer hotstring over a shorter one", function()
	-- « abde » completes over « S » that « ab » wrote, and over « T » that « xSd » made
	-- of it. The daemon undoes with what is left of the line and `typed_trigger`.
	helpers.it("gives the letters typed back, not what they had shown (undo-longer)", function()
		for typed, expected in pairs({ wabde = "wL", wxabde = "wxL" }) do
			local engine = Engine.new()
			engine:load_mappings({
				{ trigger = "ab", replacement = "S", auto_expand = true, priority = 10 },
				{ trigger = "xSd", replacement = "T", auto_expand = true, priority = 10,
					is_case_sensitive = true, is_case_sensitive_strict = true },
				{ trigger = "abde", replacement = "L", auto_expand = true, priority = 10 },
			})
			local result, line
			for ch in typed:gmatch(".") do
				result = engine:on_char(ch, {})
				line = engine:current_buffer()
				if result then engine:apply_expansion(result) end
			end
			helpers.assert_eq(engine:current_buffer(), expected)
			helpers.assert_eq(line:sub(1, #line - result.backspace_count) .. result.typed_trigger, typed)
		end
	end)
end)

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
