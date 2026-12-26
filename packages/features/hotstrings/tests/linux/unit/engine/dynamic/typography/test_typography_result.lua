--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_result.lua

--- ==============================================================================
--- MODULE: Typography Result (Linux)
--- DESCRIPTION:
--- What the daemon gets for the character just typed: nothing when typography
--- is off or may not run, the facts the rules are asked with, and the match
--- record made of their edit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Layer = require("hotstrings.engine.dynamic.typography.layer")
local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")
local Result = require("hotstrings.engine.dynamic.typography.typography_result")

--- Asks for one character over a recording layer.
--- @param world table { on, admitted, personal_only, edit, buffer, ch }
--- @return table|nil result
--- @return table seen What the layer was asked: forgets, char, context.
local function ask(world)
	local seen = { forgets = 0 }
	local saved = { Layer.is_on, Layer.typed, Layer.forget, LanguageSettings.personal_only }
	Layer.is_on = function() return world.on ~= false end
	Layer.forget = function() seen.forgets = seen.forgets + 1 end
	Layer.typed = function(char, context)
		seen.char, seen.context = char, context
		seen.before, seen.application = context.before(), context.application()
		return world.edit
	end
	LanguageSettings.personal_only = function() return world.personal_only == true end
	local buffer = world.buffer or "ab"
	local engine = {
		current_buffer = function() return buffer end,
		buffer_length = function() return world.length or #buffer end,
		buffer_starts_at_word_boundary = function() return world.at_start == true end,
	}
	local ok, result = pcall(Result.of, world.ch or "b", engine, "app.id", world.admitted ~= false)
	Layer.is_on, Layer.typed, Layer.forget, LanguageSettings.personal_only = unpack(saved)
	if not ok then error(result, 0) end
	return result, seen
end

local EDIT = { erase = " «é", insert = "x", undoable = true, opens_word = false }

helpers.describe("typography result", function()
	helpers.it("asks nothing and forgets nothing while typography is off", function()
		local result, seen = ask({ on = false, edit = EDIT, admitted = false })
		helpers.assert_eq(result, nil)
		helpers.assert_eq(seen.forgets, 0)
		helpers.assert_eq(seen.char, nil)
	end)

	helpers.it("forgets the text where typography may not run", function()
		for _, world in ipairs({ { admitted = false, edit = EDIT }, { personal_only = true, edit = EDIT } }) do
			local result, seen = ask(world)
			helpers.assert_eq(result, nil)
			helpers.assert_eq(seen.forgets, 1)
			helpers.assert_eq(seen.char, nil)
		end
	end)

	helpers.it("hands the rules the text before the character and the application", function()
		local _, seen = ask({ buffer = "l'é", ch = "é", at_start = true })
		helpers.assert_eq(seen.char, "é")
		helpers.assert_eq(seen.before, "l'")
		helpers.assert_eq(seen.application, "app.id")
		helpers.assert_eq(seen.context.start_known, true)
		helpers.assert_eq(seen.context.before_is_empty, false)
		helpers.assert_eq(seen.forgets, 0)
	end)

	helpers.it("counts the buffer in characters to say nothing comes before", function()
		local _, seen = ask({ buffer = "é", ch = "é", length = 1 })
		helpers.assert_eq(seen.context.before_is_empty, true)
		helpers.assert_eq(seen.context.start_known, false)
		_, seen = ask({ buffer = "aé", ch = "é", length = 2 })
		helpers.assert_eq(seen.context.before_is_empty, false)
	end)

	helpers.it("answers nothing when no rule does", function()
		helpers.assert_eq((ask({})), nil)
	end)

	helpers.it("makes the edit a correction the daemon can erase and undo", function()
		helpers.assert_eq((ask({ edit = EDIT })), {
			trigger = " «é", typed_trigger = " «é", replacement = "x", backspace_count = 3,
			end_char = false, consume_terminator = false, is_private = false,
			group = "autocorrection", section = "typography", final_result = false, no_undo = false,
		})
		local result = ask({ edit = { erase = "'", insert = "’", undoable = false, opens_word = true } })
		helpers.assert_eq({ result.backspace_count, result.final_result, result.no_undo }, { 1, true, true })
	end)
end)
