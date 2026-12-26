--- tests/unit/hotstrings/ui/test_hotstring_editor_validation.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Validation And Shortcut Tests
--- DESCRIPTION:
--- Which documents a save accepts, with the category it names when it refuses
--- one, and what the editor's shortcut consults before acting.
--- ==============================================================================

local helpers = require("tests.helpers")
local Validation = require("hotstrings.ui.hotstring_editor.save_validation")





-- ===============================
-- ===============================
-- ======= 1/ Validation =========
-- ===============================
-- ===============================

local function doc(entry)
	return { sections_order = { "a" }, sections = { a = { entries = { entry } } } }
end

local function entry(fields)
	local base = { trigger = "t", output = "o" }
	for key, value in pairs(fields or {}) do base[key] = value end
	return base
end

helpers.describe("hotstring editor: which saves are accepted", function()
	helpers.it("accepts a complete document", function()
		local full = entry({ is_word = true, auto_expand = false, is_case_sensitive = true,
			final_result = false, is_case_sensitive_strict = true, template = true, enabled = false,
			priority = -3 })
		for _, data in ipairs({ doc(full), { sections_order = {}, sections = {} },
			{ sections_order = { "-", "a", "-" }, sections = { a = { description = "A", entries = {} } } } }) do
			local valid, reason = Validation.validate(data)
			helpers.assert_eq(valid, true)
			helpers.assert_eq(reason, nil)
		end
	end)

	helpers.it("refuses each malformed part under its own name", function()
		local section = { entries = {} }
		local cases = {
			{ "document", "text" },
			{ "section order", { sections = {} } },
			{ "section order", { sections_order = { "a", nil, "b" }, sections = {} } },
			{ "section order", { sections_order = { first = "a" }, sections = {} } },
			{ "section order", { sections_order = { [1.5] = "a" }, sections = {} } },
			{ "section order", { sections_order = { [0] = "a" }, sections = {} } },
			{ "section map", { sections_order = {} } },
			{ "section name", { sections_order = { 1 }, sections = {} } },
			{ "section name", { sections_order = { "" }, sections = {} } },
			{ "duplicate section", { sections_order = { "a", "a" }, sections = { a = section } } },
			{ "section", { sections_order = { "a" }, sections = {} } },
			{ "description", { sections_order = { "a" }, sections = { a = { description = 1, entries = {} } } } },
			{ "entry sequence", { sections_order = { "a" }, sections = { a = {} } } },
			{ "entry sequence", { sections_order = { "a" }, sections = { a = { entries = { x = 1 } } } } },
			{ "entry", doc("text") },
			{ "entry", doc({ output = "o" }) },
			{ "entry", doc({ trigger = "t" }) },
			{ "priority", doc(entry({ priority = "1" })) },
			{ "priority", doc(entry({ priority = 0 / 0 })) },
			{ "priority", doc(entry({ priority = math.huge })) },
			{ "priority", doc(entry({ priority = -math.huge })) },
			{ "action", doc(entry({ action = 4 })) },
			{ "action", doc(entry({ workflow = "wf" })) },
			{ "unlisted section", { sections_order = {}, sections = { a = section } } },
		}
		for _, flag in ipairs({ "is_word", "auto_expand", "is_case_sensitive", "final_result",
			"is_case_sensitive_strict", "template", "enabled" }) do
			cases[#cases + 1] = { "entry flag", doc(entry({ [flag] = "true" })) }
		end
		for index, case in ipairs(cases) do
			local valid, reason = Validation.validate(case[2])
			helpers.assert_eq(valid, false, "case " .. index)
			helpers.assert_eq(reason, case[1], "case " .. index)
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Shortcut ===========
-- ===============================
-- ===============================

local SHORTCUT = { "hotstrings.ui.hotstring_editor", "hotstrings.engine.catalogue.selected_text",
	"core.ui.ui.builder", "hotstrings.adapters.editor_selection", "hotstrings.engine.expander",
	"hotstrings.ui.hotstring_editor.opening" }

helpers.describe("hotstring editor: its shortcut", function()
	helpers.it("consults the editor's window, the selection and the last typed word", function()
		helpers.with_fresh_modules(SHORTCUT, function()
			local view, shown, got = {}, nil, nil
			local editor = { window = function() return shown end, is_open = function() return true end,
				open_with_intent = function() end }
			local capture, typed, toggle = function() end, function() end, function() end
			package.loaded["hotstrings.ui.hotstring_editor"] = editor
			package.loaded["core.ui.ui.builder"] = { is_window_focused = function(window) return window == view end }
			package.loaded["hotstrings.adapters.editor_selection"] = { capture = capture }
			package.loaded["hotstrings.engine.expander"] = { last_typed_word = typed }
			package.loaded["hotstrings.engine.catalogue.selected_text"] = { open_from_shortcut = function(ports)
				got = ports
				return "answer"
			end }
			local Opening = require("hotstrings.ui.hotstring_editor.opening")
			helpers.assert_eq(Opening.open_from_shortcut(toggle), "answer")
			helpers.assert_eq(got.in_editor(), false, "no window, so not typing in it")
			shown = view
			helpers.assert_eq(got.in_editor(), true)
			shown = {}
			helpers.assert_eq(got.in_editor(), false)
			helpers.assert_eq(got.is_open, editor.is_open)
			helpers.assert_eq(got.open, editor.open_with_intent)
			helpers.assert_eq(got.capture, capture)
			helpers.assert_eq(got.typed_word, typed)
			helpers.assert_eq(got.toggle, toggle)
		end)
	end)
end)
