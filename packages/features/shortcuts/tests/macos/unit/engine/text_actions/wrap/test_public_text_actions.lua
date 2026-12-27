--- tests/unit/shortcuts/engine/text_actions/wrap/test_public_text_actions.lua

--- ==============================================================================
--- MODULE: Public Text Actions
--- DESCRIPTION:
--- What select_line, select_word, the copied-selection actions, the
--- Accessibility reading and the symbol-over-selection entry point answer and
--- send, including every argument they refuse.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local PLAIN = World.PLAIN_UTI
local logged = World.logged

local SELECTORS = {
	{ name = "select_line", strokes = { "cmd+left", "cmd+shift+right" } },
	{ name = "select_word", strokes = { "alt+right", "alt+shift+left" } },
}

helpers.describe("select line and word", function()
	for _, case in ipairs(SELECTORS) do
		helpers.it(case.name .. " sends its two strokes in order, without delay", function()
			World.run(nil, function(world)
				helpers.assert_eq(world.text[case.name](), true)
				helpers.assert_eq(world.typed, case.strokes)
				helpers.assert_eq(world.stroke_delays, { 0, 0 })
			end)
		end)

		for index = 1, 2 do
			helpers.it(case.name .. " answers false when stroke " .. index .. " is refused", function()
				World.run(nil, function(world)
					world.plan.stroke = { index == 2 and "ok" or "false", index == 2 and "false" or nil }
					helpers.assert_eq(world.text[case.name](), false)
					helpers.assert_eq(#world.typed, index - 1)
				end)
			end)
		end

		helpers.it(case.name .. " sends nothing while paused", function()
			World.run(nil, function(world)
				world.text.pause_text_actions()
				helpers.assert_eq(world.text[case.name](), false)
				helpers.assert_eq(world.typed, {})
			end)
		end)

		helpers.it(case.name .. " sends nothing while a text action owns the sink", function()
			World.run(nil, function(world)
				world.text.surround_with_parens("gestures")
				helpers.assert_eq(world.text[case.name](), false)
				helpers.assert_eq(world.typed, {})
			end)
		end)

		for _, event in ipairs({ "a pause", "a text action" }) do
			helpers.it(case.name .. " stops after one stroke when " .. event .. " arrives", function()
				World.run(nil, function(world)
					world.plan.stroke = { function()
						if event == "a pause" then world.text.pause_text_actions()
						else world.text.surround_with_parens("gestures") end
						return true
					end }
					helpers.assert_eq(world.text[case.name](), false)
					helpers.assert_eq(world.typed, {})
				end)
			end)
		end
	end
end)

local function pasted_text(world)
	for _, paste in ipairs(world.pasted) do
		if paste.stroke == "cmd+v" then return paste.text end
	end
end

local function assert_restored(world)
	helpers.assert_eq(world.clipboard, world.initial)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
end

helpers.describe("wrap the copied selection", function()
	helpers.it("pastes the delimiters around what Cmd+C copied", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.text.wrap_copied_selection("<", ">>"), true)
			world.drive("abc")
			helpers.assert_eq(pasted_text(world), "<abc>>")
			assert_restored(world)
		end)
	end)

	local INVALID = {
		{ name = "a missing opener", args = { nil, ")" } },
		{ name = "an empty opener", args = { "", ")" } },
		{ name = "a numeric opener", args = { 1, ")" } },
		{ name = "a missing closer", args = { "(" } },
		{ name = "an empty closer", args = { "(", "" } },
		{ name = "a numeric closer", args = { "(", 2 } },
	}
	for _, case in ipairs(INVALID) do
		helpers.it("refuses " .. case.name, function()
			World.run(nil, function(world)
				helpers.assert_eq(world.text.wrap_copied_selection(case.args[1], case.args[2]), false)
				helpers.assert_eq(world.calls.clear, 0)
				helpers.assert_true(logged(world, "error", "invalid delimiters"))
			end)
		end)
	end
end)

--- Requires the call to raise with the given message.
local function refused_with(call, says)
	local ok, failure = pcall(call)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(failure):find(says, 1, true) ~= nil, tostring(failure))
end

--- Reads the copied selection and reports what each callback received.
local function read(world, selection, is_selection, no_empty)
	local seen = { selections = {}, empties = 0 }
	local on_empty = function() seen.empties = seen.empties + 1 end
	if no_empty then on_empty = nil end
	helpers.assert_eq(world.text.read_copied_selection(nil, function(value)
		seen.selections[#seen.selections + 1] = value
		seen.clipboard = world.clipboard
	end, on_empty, nil, is_selection), true)
	world.drive(selection)
	return seen
end

helpers.describe("read the copied selection", function()
	helpers.it("hands over the selection once the clipboard is back", function()
		World.run(nil, function(world)
			local seen = read(world, "abc")
			helpers.assert_eq(seen.selections, { "abc" })
			helpers.assert_eq(seen.empties, 0)
			helpers.assert_eq(seen.clipboard, world.initial)
			helpers.assert_eq(pasted_text(world), nil)
			assert_restored(world)
		end)
	end)

	helpers.it("takes a copy the caller accepts as a selection", function()
		World.run(nil, function(world)
			local seen = read(world, "abc", function() return true end)
			helpers.assert_eq(seen.selections, { "abc" })
		end)
	end)

	helpers.it("counts a copy made without a selection as empty", function()
		World.run(nil, function(world)
			local seen = read(world, "whole line", function() return false end)
			helpers.assert_eq(seen.selections, {})
			helpers.assert_eq(seen.empties, 1)
		end)
	end)

	helpers.it("runs on_empty once when nothing is selected", function()
		World.run(nil, function(world)
			local seen = read(world, nil)
			helpers.assert_eq(seen.selections, {})
			helpers.assert_eq(seen.empties, 1)
			assert_restored(world)
		end)
	end)

	helpers.it("needs no on_empty", function()
		World.run(nil, function(world)
			local seen = read(world, "line", function() return false end, true)
			helpers.assert_eq(seen.selections, {})
			helpers.assert_eq(logged(world, "error", "callback failed"), false)
			assert_restored(world)
		end)
	end)

	helpers.it("names the argument it refuses", function()
		World.run(nil, function(world)
			refused_with(function() world.text.read_copied_selection(nil, "x") end,
				"read_copied_selection: on_selection must be a function")
			refused_with(function() world.text.read_copied_selection(nil, print, "x") end,
				"read_copied_selection: on_empty must be a function or nil")
			helpers.assert_eq(world.calls.clear, 0)
		end)
	end)
end)

helpers.describe("replace the copied selection", function()
	local function replace(world, selection)
		local verdicts = {}
		helpers.assert_eq(world.text.replace_copied_selection("old", "new", nil, function(matched)
			verdicts[#verdicts + 1] = matched
		end), true)
		world.drive(selection)
		return verdicts
	end

	helpers.it("pastes over the selection the text was made from", function()
		World.run(nil, function(world)
			helpers.assert_eq(replace(world, "old"), { true })
			helpers.assert_eq(pasted_text(world), "new")
			assert_restored(world)
		end)
	end)

	helpers.it("leaves another selection alone", function()
		World.run(nil, function(world)
			helpers.assert_eq(replace(world, "older"), { false })
			helpers.assert_eq(pasted_text(world), nil)
			assert_restored(world)
		end)
	end)

	local INVALID = {
		{ args = { nil, "new", print }, says = "expected and text must be non-empty strings" },
		{ args = { "", "new", print }, says = "expected and text must be non-empty strings" },
		{ args = { "old", nil, print }, says = "expected and text must be non-empty strings" },
		{ args = { "old", "", print }, says = "expected and text must be non-empty strings" },
		{ args = { "old", "new" }, says = "on_checked must be a function" },
	}
	for index, case in ipairs(INVALID) do
		helpers.it("refuses wrong arguments, case " .. index, function()
			World.run(nil, function(world)
				refused_with(function()
					world.text.replace_copied_selection(case.args[1], case.args[2], nil, case.args[3])
				end, "replace_copied_selection: " .. case.says)
				helpers.assert_eq(world.calls.clear, 0)
			end)
		end)
	end
end)

--- Installs an Accessibility tree whose focused element answers `selected`.
local function accessibility(selected, fault)
	local element = { attributeValue = function()
		if fault == "element" then error("AX element gone") end
		return selected
	end }
	package.loaded["hs.axuielement"] = { systemWideElement = function()
		if fault == "system" then error("AX unavailable") end
		return { attributeValue = function()
			if fault == "unfocused" then return nil end
			return element
		end }
	end }
end

local function with_accessibility(callback)
	helpers.with_stub_scope({ "hs.axuielement" }, function()
		World.run(nil, callback)
	end)
end

local READINGS = {
	{ name = "a selection", selected = "abc", answer = { "abc", true } },
	{ name = "an empty selection", selected = "", answer = { nil, true } },
	{ name = "no selection attribute", selected = nil, answer = { nil, false } },
	{ name = "a non-text attribute", selected = 4, answer = { nil, false } },
	{ name = "a raising element", selected = "abc", fault = "element", answer = {} },
	{ name = "no focused element", selected = "abc", fault = "unfocused", answer = {} },
	{ name = "an unavailable tree", selected = "abc", fault = "system", answer = {} },
}

helpers.describe("read the Accessibility selection", function()
	for _, case in ipairs(READINGS) do
		helpers.it("answers for " .. case.name, function()
			with_accessibility(function(world)
				accessibility(case.selected, case.fault)
				local selected, answered = world.text.read_ax_selection()
				helpers.assert_eq(selected, case.answer[1])
				helpers.assert_eq(answered, case.answer[2])
			end)
		end)
	end

	helpers.it("answers nothing without the Accessibility module", function()
		with_accessibility(function(world)
			package.loaded["hs.axuielement"] = false
			helpers.assert_eq(world.text.read_ax_selection(), nil)
		end)
	end)
end)

helpers.describe("a symbol typed over a selection", function()
	helpers.it("wraps the selection", function()
		with_accessibility(function(world)
			accessibility("abc")
			helpers.assert_eq(world.text.surround_selection_if_selected("(", "(", ")"), true)
			helpers.assert_eq(world.clipboard, { [PLAIN] = "(abc)" })
		end)
	end)

	helpers.it("types the symbol when nothing is selected", function()
		with_accessibility(function(world)
			accessibility("")
			helpers.assert_eq(world.text.surround_selection_if_selected("(", "(", ")"), true)
			helpers.assert_eq(world.typed, { "(" })
			world.plan.strokes = { "false" }
			helpers.assert_eq(world.text.surround_selection_if_selected("(", "(", ")"), false)
		end)
	end)

	helpers.it("does nothing while paused", function()
		with_accessibility(function(world)
			accessibility("abc")
			world.text.pause_text_actions()
			helpers.assert_eq(world.text.surround_selection_if_selected("(", "(", ")"), false)
			helpers.assert_eq(world.typed, {})
			helpers.assert_eq(world.calls.set, 0)
		end)
	end)
end)
