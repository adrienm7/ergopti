--- tests/unit/hotstrings/engine/expander/owners/test_typed_text_erase.lua

--- ==============================================================================
--- MODULE: Erasing a Text Typed by Hand
--- DESCRIPTION:
--- The strict reminder mode erases a text the user typed although a hotstring
--- writes it: what is deleted, what the buffer holds after, and what the next
--- Backspace can bring back.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.expander.typed_text_erase"

--- Runs a case over a fake replacement: it records the deletes and runs the
--- commit as the expander does once the deletes are admitted.
local function erasing(state, options, body)
	options = options or {}
	local record = { logs = {}, deletes = {}, context = {} }
	helpers.with_fresh_modules({ NAME, "core.logger.engine.logger", "ai.engine.api.context" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(_, message, ...)
				record.logs[#record.logs + 1] = level .. " " .. string.format(message, ...)
			end
		end })
		package.loaded["ai.engine.api.context"] = { replace_tail = function(_, count, text)
			record.context[#record.context + 1] = { count, text }
		end }
		local function replace(deletes, emit, commit, final, private_log, kind, label, private)
			record.deletes[#record.deletes + 1] = deletes
			record.emitted = { emit() }
			record.flags = { final, private_log, kind, label, private }
			if options.refuse then return false end
			commit()
			return true
		end
		record.erase = require(NAME).new(state, replace, function() return 500 end)
		body(record)
	end)
	return record
end

helpers.describe("erasing a text typed by hand", function()
	helpers.it("deletes what is on screen and keeps the text before it", function()
		local state = { buffer = "été néon ", start_is_word_boundary = true, backspace_restore_enabled = true,
			llm_context_text = "été néon " }
		local record = erasing(state, {}, function(record)
			local undone = function() end
			record.undone = undone
			helpers.assert_eq(record.erase("néon", " ", " ", 1, 900, undone), true)
		end)
		helpers.assert_eq(record.deletes, { 4 }, "one delete per character, the held space is not on screen")
		helpers.assert_eq(record.emitted, { 0, "", "", 0 })
		helpers.assert_eq(record.flags, { false, false, "hotstring", "reminder", false })
		helpers.assert_eq(state.buffer, "été ")
		helpers.assert_eq(record.context, { { 5, "" } }, "the four erased characters and the end character")
		helpers.assert_eq(state.undoable, { trigger = "néon ", typed = "", is_private = false, buffer_after = "été ",
			committed_ms = 500, window_ms = 900, buffer_before = "été ", boundary_before = true,
			on_undone = record.undone })
		helpers.assert_eq(record.logs, { "debug Typed text erased: 5 char(s)." })
	end)

	helpers.it("erases a closing mark left on screen after the text", function()
		local state = { buffer = "abc) ", backspace_restore_enabled = true }
		local record = erasing(state, {}, function(record)
			helpers.assert_eq(record.erase("abc", ") ", " ", 1, 100), true)
		end)
		helpers.assert_eq(record.deletes, { 4 })
		helpers.assert_eq(state.buffer, "")
		helpers.assert_eq(state.undoable.boundary_before, false)
		helpers.assert_eq(record.context, {}, "without an AI context there is none to correct")
	end)

	helpers.it("offers no Backspace undo when the option is off", function()
		for _, enabled in ipairs({ false, "yes" }) do
			local state = { buffer = "abc ", backspace_restore_enabled = enabled, undoable = { trigger = "old" } }
			erasing(state, {}, function(record)
				helpers.assert_eq(record.erase("abc", " ", " ", 1, 100), true)
			end)
			helpers.assert_nil(state.undoable, tostring(enabled))
		end
	end)

	helpers.it("refuses when the buffer no longer ends with the text", function()
		for _, case in ipairs({ { "abd ", "abc", " " }, { "abc ", "abc", "." } }) do
			local state = { buffer = case[1] }
			local record = erasing(state, {}, function(record)
				helpers.assert_eq(record.erase("abc", case[3], " ", 1, 100), false)
			end)
			helpers.assert_eq(record.deletes, {}, case[1])
			helpers.assert_eq(state.buffer, case[1])
			helpers.assert_eq(record.logs, { "error Erase refused: the buffer no longer ends with the typed text." })
		end
	end)

	helpers.it("keeps the buffer and the undo record when the erase is not sent", function()
		local state = { buffer = "abc ", backspace_restore_enabled = true, undoable = "kept" }
		local record = erasing(state, { refuse = true }, function(record)
			helpers.assert_eq(record.erase("abc", " ", " ", 1, 100), false)
		end)
		helpers.assert_eq(state.buffer, "abc ")
		helpers.assert_eq(state.undoable, "kept")
		helpers.assert_eq(record.logs, {})
	end)
end)

helpers.describe("hotstring section cache keys", function()
	local Keys = require("hotstrings.engine.expander.section_keys")

	helpers.it("keeps the historical key and gives each pair its own current key", function()
		helpers.assert_eq(Keys.legacy("a_b", "c"), "hotstrings_section_a_b_c")
		helpers.assert_eq(Keys.current("a_b", "c"), "hotstrings_section2_3_a_bc")
		helpers.assert_true(Keys.current("a", "bc") ~= Keys.current("ab", "c"))
		helpers.assert_eq(Keys.current(1, 2), "hotstrings_section2_1_12")
	end)

	helpers.it("clears both keys and reports a delete that failed", function()
		for _, failing in ipairs({ "none", "hotstrings_section_g_s", "hotstrings_section2_1_gs" }) do
			local deleted = {}
			local cleared = Keys.clear({ delete = function(key)
				deleted[#deleted + 1] = key
				return key ~= failing
			end }, "g", "s")
			helpers.assert_eq(cleared, failing == "none", failing)
			helpers.assert_eq(deleted, { "hotstrings_section2_1_gs", "hotstrings_section_g_s" }, failing)
		end
	end)
end)
