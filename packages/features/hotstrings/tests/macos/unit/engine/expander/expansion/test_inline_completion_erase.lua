--- tests/unit/hotstrings/engine/expander/expansion/test_inline_completion_erase.lua

--- ==============================================================================
--- MODULE: Regression — an address bar's inline completion eats one Backspace
--- DESCRIPTION:
--- In a browser address bar, « abc » shows « abc|def.com » with the completed
--- suffix selected. The expansion's first Backspace only cleared that selection,
--- so « abc★ » left « ab » before the output (maintainer, macOS, 2026-12-09);
--- a plain text field erased everything. The erase now counts one more
--- Backspace when the focused browser field holds a selection, and only then.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A text field: typed text, a selection after the caret, Backspace as a browser applies it.
local function field(typed, selected)
	local self = { text = typed, selected = selected or "" }
	function self.backspace()
		if self.selected ~= "" then self.selected = "" return end
		self.text = self.text:sub(1, utf8.offset(self.text, -1) - 1)
	end
	return self
end

--- Loads the expander with the browser probe answering `length`.
local function expander_with(length)
	local calls = 0
	package.loaded["ai.engine.prediction.app_filter"] = {
		inline_completion_length = function() calls = calls + 1 return length end,
	}
	package.loaded["hotstrings.engine.expander.expander"] = nil
	local Expander = require("hotstrings.engine.expander.expander")
	return Expander, function() return calls end
end

helpers.describe("expander: an inline completion is cleared before the trigger (inline-completion-erase)", function()
	helpers.it("erases the whole trigger of an address bar that selected a completion (inline-completion-erase)", function()
		local Expander = expander_with(7)
		local bar = field("abc\226\152\133", "def.com")
		local backspaces = Expander.erase_count_for_field(4)
		helpers.assert_eq(backspaces, 5, "one more Backspace for the selection")
		for _ = 1, backspaces do bar.backspace() end
		helpers.assert_eq(bar.text, "", "nothing of « abc★ » is left")
		helpers.assert_eq(bar.selected, "")
	end)

	helpers.it("keeps the exact count in a field with nothing selected (inline-completion-erase)", function()
		local Expander = expander_with(0)
		local note = field("xy abc", "")
		local backspaces = Expander.erase_count_for_field(3)
		helpers.assert_eq(backspaces, 3)
		for _ = 1, backspaces do note.backspace() end
		helpers.assert_eq(note.text, "xy ", "the text before the trigger stays")
	end)

	helpers.it("asks nothing when there is nothing to erase (inline-completion-erase)", function()
		local Expander, calls = expander_with(5)
		helpers.assert_eq(Expander.erase_count_for_field(0), 0)
		helpers.assert_eq(calls(), 0, "no Accessibility read for an output that erases nothing")
	end)

	helpers.it("every replacement takes its Backspaces from the field count (inline-completion-erase)", function()
		local src = helpers.read_driver_source("function M.perform_text_replacement")
		helpers.assert_true(type(src) == "string" and src ~= "", "the expander source must be readable")
		helpers.assert_true(src:find("deletes = M.erase_count_for_field(deletes)", 1, true) ~= nil,
			"the single replacement choke-point counts the inline completion")
	end)

	helpers.it("a template entry erases through the same choke-point (inline-completion-erase)", function()
		local src = helpers.read_driver_source("local function fire_template(")
		helpers.assert_true(type(src) == "string", "the expander source must be readable")
		local body = src:match("local function fire_template%(.-\n(.-)\nend\n")
		helpers.assert_true(body ~= nil, "fire_template must exist")
		helpers.assert_true(body:find("M.perform_text_replacement(", 1, true) ~= nil,
			"a template's erase counts the inline completion as every replacement does")
	end)

	-- The stubbed probe must not reach another file's expander.
	package.loaded["ai.engine.prediction.app_filter"] = nil
	package.loaded["hotstrings.engine.expander.expander"] = nil
end)

helpers.describe("app filter: the inline completion of a browser field (inline-completion-erase)", function()
	local function filter_with(bundle, range)
		local reads = 0
		local front = {
			bundleID = function() return bundle end,
			pid = function() return 42 end,
		}
		local saved_app, saved_ax = hs.application, hs.axuielement
		hs.application = { frontmostApplication = function() return front end }
		hs.axuielement = { applicationElementForPID = function()
			return { attributeValue = function(_, name)
				reads = reads + 1
				if name == "AXFocusedUIElement" then
					return { attributeValue = function(_, attribute)
						reads = reads + 1
						if attribute == "AXSelectedTextRange" then return range end
					end }
				end
			end }
		end }
		package.loaded["ai.engine.prediction.app_filter"] = nil
		local ok, Filter = pcall(require, "ai.engine.prediction.app_filter")
		local length = ok and Filter.inline_completion_length() or error(Filter)
		hs.application, hs.axuielement = saved_app, saved_ax
		package.loaded["ai.engine.prediction.app_filter"] = nil
		return length, reads
	end

	helpers.it("reads the selected length of a browser's focused field (inline-completion-erase)", function()
		local length = filter_with("com.google.Chrome", { location = 3, length = 7 })
		helpers.assert_eq(length, 7)
		helpers.assert_eq((filter_with("com.apple.Safari", { location = 3, length = 0 })), 0)
	end)

	helpers.it("never asks Accessibility outside a browser (inline-completion-erase)", function()
		local length, reads = filter_with("com.apple.TextEdit", { location = 3, length = 7 })
		helpers.assert_eq(length, 0)
		helpers.assert_eq(reads, 0, "a plain application pays no Accessibility read in the key callback")
	end)
end)

-- The shared vectors every driver replays, through the expander's own count.
require("tests.lua.hotstrings.inline_completion_erase_contract").register(helpers,
	helpers.shared("tests/corpus/hotstrings/inline_completion_erase_vectors.json"),
	function(erase, selected)
		local Expander = expander_with(selected)
		local backspaces = Expander.erase_count_for_field(erase)
		package.loaded["ai.engine.prediction.app_filter"] = nil
		package.loaded["hotstrings.engine.expander.expander"] = nil
		return backspaces
	end, "macOS")
