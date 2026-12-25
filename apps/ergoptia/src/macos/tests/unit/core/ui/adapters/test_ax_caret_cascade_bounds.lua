--- tests/unit/core/ui/adapters/test_ax_caret_cascade_bounds.lua

--- ==============================================================================
--- MODULE: Accessibility Caret Cascade Bounds
--- DESCRIPTION:
--- Drives the caret resolver over a recording focused field: which attribute is
--- asked with which range, both sides of every height bound, the exact anchor
--- of each source, the source memory, and the stop at the first unanswered
--- read. A wrong branch places the tooltip on the line above or far from the
--- caret; one read too many freezes typing for another messaging timeout.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"core.ui.adapters.ax_caret", "core.logger.engine.logger", "onboarding.adapters.accessibility_permission",
	"core.ui.adapters.ax_web_accessibility", "core.ui.adapters.ax_caret_observer", "core.timing.engine.timings",
	"hs.axuielement",
}

local MAX = 100
local UNANSWERED = "Messaging failed"

local function box(x, y, w, h) return { x = x, y = y, w = w, h = h } end

--- Loads a fresh resolver. f.reads[attribute] answers an attribute; f.log lists
--- every read in order as { name, param }.
local function with_caret(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { reads = {}, log = {}, ensured = {}, infos = 0, errors = 0, now = 0, ensure_status = "manual" }
		local logger = helpers.make_logger_stub()
		logger.info = function() f.infos = f.infos + 1 end
		logger.error = function() f.errors = f.errors + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["onboarding.adapters.accessibility_permission"] = { UNANSWERED_ERROR = UNANSWERED }
		package.loaded["core.ui.adapters.ax_web_accessibility"] = { ensure = function(pid, text)
			f.ensured[#f.ensured + 1] = { pid, text }
			return f.ensure_status
		end }
		package.loaded["core.ui.adapters.ax_caret_observer"] = { now_ms = function() return f.now end }
		package.loaded["core.timing.engine.timings"] = { ms = function(section, key)
			assert(section == "tooltip" and key == "caret_layer_memory_ms", "unexpected timing")
			return 1000
		end }
		local function answer(name, param)
			f.log[#f.log + 1] = { name, param }
			local reader = f.reads[name]
			if not reader then return nil end
			return reader(param)
		end
		f.element = {
			attributeValue = function(self, name)
				assert(rawequal(self, f.element), "a method call passes the element")
				return answer(name)
			end,
			parameterizedAttributeValue = function(_, name, param) return answer(name, param) end,
		}
		f.focused = f.element
		package.loaded["hs.axuielement"] = { systemWideElement = function()
			return { attributeValue = function(_, name)
				assert(name == "AXFocusedUIElement", "unexpected system read " .. name)
				if f.focus_error then return nil, f.focus_error end
				return f.focused
			end }
		end }
		f.caret = require("core.ui.adapters.ax_caret")
		body(f)
	end)
end

local function asked(f, name)
	local params = {}
	for _, entry in ipairs(f.log) do if entry[1] == name then params[#params + 1] = entry[2] or true end end
	return params
end

--- A field with a collapsed selection at `location` and a box per range.
local function range_field(f, location, boxes, previous_text)
	f.reads.AXSelectedTextRange = function() return { location = location, length = 0 } end
	f.reads.AXBoundsForRange = function(range) return boxes[range.location .. ":" .. range.length] end
	f.reads.AXStringForRange = function() return previous_text end
end

local function line_field(f, bounds)
	f.reads.AXInsertionPointLineNumber = function() return 0 end
	f.reads.AXRangeForLine = function(line) return { line = line } end
	f.reads.AXBoundsForRange = function() return bounds end
end

helpers.describe("ax_caret: the application switch", function()
	helpers.it("asks it with the unanswered text before any read", function()
		with_caret(function(f)
			range_field(f, 3, { ["3:0"] = box(10, 20, 0, 18) })
			local anchor, unanswered, element = f.caret.resolve(7, MAX)
			helpers.assert_eq(f.ensured, { { 7, UNANSWERED } })
			helpers.assert_eq(anchor, { x = 10, y = 20, h = 18, type = "caret" })
			helpers.assert_eq(unanswered, false)
			helpers.assert_true(rawequal(element, f.element))
		end)
	end)

	helpers.it("reads nothing when the switch was left unanswered", function()
		with_caret(function(f)
			f.ensure_status = "unanswered"
			local anchor, unanswered, element = f.caret.resolve(7, MAX)
			helpers.assert_nil(anchor)
			helpers.assert_eq(unanswered, true)
			helpers.assert_nil(element)
			helpers.assert_eq(f.log, {})
		end)
	end)

	helpers.it("skips the switch without a pid", function()
		with_caret(function(f)
			range_field(f, 3, { ["3:0"] = box(10, 20, 2, 18) })
			helpers.assert_eq(f.caret.resolve(nil, MAX).x, 10)
			helpers.assert_eq(f.ensured, {})
		end)
	end)

	helpers.it("answers nothing without a focused element", function()
		with_caret(function(f)
			f.focused = nil
			local anchor, unanswered, element = f.caret.resolve(1, MAX)
			helpers.assert_nil(anchor)
			helpers.assert_eq(unanswered, false)
			helpers.assert_nil(element)
		end)
	end)
end)

helpers.describe("ax_caret: the selected range", function()
	helpers.it("asks the zero-length box of the caret, width or not", function()
		with_caret(function(f)
			range_field(f, 5, { ["5:0"] = { x = 30, y = 40, h = 18 } })
			helpers.assert_eq(f.caret.resolve(1, MAX), { x = 30, y = 40, h = 18, type = "caret" })
			helpers.assert_eq(asked(f, "AXBoundsForRange"), { { location = 5, length = 0 } })
			helpers.assert_eq(asked(f, "AXStringForRange"), {})
		end)
	end)

	helpers.it("uses the right edge of the previous character", function()
		with_caret(function(f)
			range_field(f, 5, { ["4:1"] = box(30, 40, 9, 18), ["5:1"] = box(90, 40, 9, 18) }, "a")
			helpers.assert_eq(f.caret.resolve(1, MAX), { x = 39, y = 40, h = 18, type = "caret" })
			helpers.assert_eq(asked(f, "AXStringForRange"), { { location = 4, length = 1 } })
			helpers.assert_eq(asked(f, "AXBoundsForRange"),
				{ { location = 5, length = 0 }, { location = 4, length = 1 } })
		end)
	end)

	helpers.it("reads the character at position one", function()
		with_caret(function(f)
			range_field(f, 1, { ["0:1"] = box(30, 40, 9, 18) }, "a")
			helpers.assert_eq(f.caret.resolve(1, MAX).x, 39)
		end)
	end)

	for label, previous in pairs({ ["a line feed"] = "\n", ["a carriage return"] = "\r", ["no text"] = false }) do
		helpers.it("takes the next character after " .. label, function()
			with_caret(function(f)
				range_field(f, 5, { ["4:1"] = box(900, 10, 9, 18), ["5:1"] = box(90, 40, 9, 18) }, previous or 3)
				helpers.assert_eq(f.caret.resolve(1, MAX), { x = 90, y = 40, h = 18, type = "caret" })
			end)
		end)
	end

	helpers.it("reads no previous character at the start of the field", function()
		with_caret(function(f)
			range_field(f, 0, { ["0:1"] = box(90, 40, 9, 18) }, "a")
			helpers.assert_eq(f.caret.resolve(1, MAX).x, 90)
			helpers.assert_eq(asked(f, "AXStringForRange"), {})
		end)
	end)

	helpers.it("asks no box before the start of the text", function()
		with_caret(function(f)
			range_field(f, -1, {})
			helpers.assert_nil(f.caret.resolve(1, MAX))
			helpers.assert_eq(asked(f, "AXBoundsForRange"), {})
		end)
	end)

	for label, range in pairs({ ["no range"] = false, ["a range without a location"] = {}, ["a number"] = 4 }) do
		helpers.it("goes to the line with " .. label, function()
			with_caret(function(f)
				line_field(f, box(1, 2, 300, 18))
				f.reads.AXSelectedTextRange = function() return range or nil end
				helpers.assert_eq(f.caret.resolve(1, MAX), { x = 1, y = 2, h = 18, type = "caret" })
			end)
		end)
	end

	helpers.it("accepts a box just under the bound and refuses one at it", function()
		for _, case in ipairs({ { MAX - 1, "caret" }, { MAX, nil }, { MAX + 1, nil } }) do
			with_caret(function(f)
				range_field(f, 5, { ["5:0"] = box(10, 20, 0, case[1]) })
				local anchor = f.caret.resolve(1, MAX)
				helpers.assert_eq(anchor and anchor.type, case[2], "height " .. case[1])
			end)
		end
	end)
end)

helpers.describe("ax_caret: the insertion line", function()
	helpers.it("asks the line's range, then its box", function()
		with_caret(function(f)
			line_field(f, box(5, 6, 300, MAX - 1))
			helpers.assert_eq(f.caret.resolve(1, MAX), { x = 5, y = 6, h = MAX - 1, type = "caret" })
			helpers.assert_eq(asked(f, "AXRangeForLine"), { 0 })
			helpers.assert_eq(asked(f, "AXBoundsForRange"), { { line = 0 } })
		end)
	end)

	local refused = {
		{ "a zero height", box(5, 6, 300, 0) }, { "a height at the bound", box(5, 6, 300, MAX) },
		{ "no x", { y = 6, h = 18 } }, { "no y", { x = 5, h = 18 } }, { "no height", { x = 5, y = 6 } },
		{ "a number", 9 },
	}
	for _, case in ipairs(refused) do
		helpers.it("refuses a line box with " .. case[1], function()
			with_caret(function(f)
				line_field(f, case[2])
				helpers.assert_nil(f.caret.resolve(1, MAX))
			end)
		end)
	end

	helpers.it("asks no box without a line or its range", function()
		for _, missing in ipairs({ "AXInsertionPointLineNumber", "AXRangeForLine" }) do
			with_caret(function(f)
				line_field(f, box(5, 6, 300, 18))
				f.reads[missing] = nil
				helpers.assert_nil(f.caret.resolve(1, MAX))
				helpers.assert_eq(asked(f, "AXBoundsForRange"), {})
			end)
		end
	end)
end)

helpers.describe("ax_caret: the field's frame", function()
	local frame = { x = 100, y = 200, w = 50, h = 30 }

	helpers.it("centres under the field and returns no element to follow", function()
		with_caret(function(f)
			f.reads.AXFrame = function() return frame end
			local anchor, unanswered, element = f.caret.resolve(9, MAX)
			helpers.assert_eq(anchor, { x = 125, y = 230, h = 0, type = "input_box" })
			helpers.assert_eq(unanswered, false)
			helpers.assert_nil(element)
		end)
	end)

	helpers.it("needs all four of the frame's values", function()
		for _, missing in ipairs({ "x", "y", "w", "h" }) do
			with_caret(function(f)
				local partial = { x = 1, y = 2, w = 3, h = 4 }
				partial[missing] = nil
				f.reads.AXFrame = function() return partial end
				helpers.assert_nil(f.caret.resolve(9, MAX), missing)
				helpers.assert_eq(f.infos, 0)
			end)
		end
		with_caret(function(f)
			f.reads.AXFrame = function() return "frame" end
			helpers.assert_nil(f.caret.resolve(9, MAX))
		end)
	end)

	helpers.it("logs the coarse placement once per application, within a bound of 64", function()
		with_caret(function(f)
			f.reads.AXFrame = function() return frame end
			f.caret.resolve(nil, MAX)
			helpers.assert_eq(f.infos, 0)
			for pid = 1, 64 do f.caret.resolve(pid, MAX) end
			f.caret.resolve(1, MAX)
			f.caret.resolve(64, MAX)
			helpers.assert_eq(f.infos, 64)
			f.caret.resolve(65, MAX)
			f.caret.resolve(1, MAX)
			helpers.assert_eq(f.infos, 66, "a full set starts again")
			f.caret.resolve(65, MAX)
			helpers.assert_eq(f.infos, 66)
		end)
	end)
end)

helpers.describe("ax_caret: unanswered reads", function()
	local reads = { "AXSelectedTextRange", "AXBoundsForRange", "AXStringForRange",
		"AXInsertionPointLineNumber", "AXRangeForLine", "AXFrame" }

	--- A field where every source runs and only the frame answers.
	local function exhausted(f)
		range_field(f, 5, {}, "a")
		f.reads.AXInsertionPointLineNumber = function() return 2 end
		f.reads.AXRangeForLine = function() return { location = 0, length = 1 } end
		f.reads.AXFrame = function() return { x = 0, y = 0, w = 2, h = 2 } end
	end

	for _, name in ipairs(reads) do
		helpers.it("stops at an unanswered " .. name, function()
			with_caret(function(f)
				exhausted(f)
				f.reads[name] = function() return nil, "AX: " .. UNANSWERED .. " (timeout)" end
				local anchor, unanswered, element = f.caret.resolve(1, MAX)
				helpers.assert_nil(anchor)
				helpers.assert_eq(unanswered, true)
				helpers.assert_nil(element)
				helpers.assert_eq(f.log[#f.log][1], name, "no read after the unanswered one")
			end)
		end)

		helpers.it("goes on after another error of " .. name, function()
			with_caret(function(f)
				exhausted(f)
				f.reads[name] = function() return nil, "kAXErrorNoValue" end
				local _, unanswered = f.caret.resolve(1, MAX)
				helpers.assert_eq(unanswered, false)
			end)
		end)
	end

	helpers.it("keeps a value that came with an error text", function()
		with_caret(function(f)
			exhausted(f)
			f.reads.AXFrame = function() return { x = 0, y = 0, w = 2, h = 2 }, UNANSWERED end
			local anchor, unanswered = f.caret.resolve(1, MAX)
			helpers.assert_eq(anchor.type, "input_box")
			helpers.assert_eq(unanswered, false)
		end)
	end)

	helpers.it("reports an unanswered focus read, and a raised messaging failure", function()
		with_caret(function(f)
			f.focus_error = UNANSWERED
			local _, unanswered = f.caret.resolve(1, MAX)
			helpers.assert_eq(unanswered, true)
		end)
		for text, want in pairs({ [UNANSWERED] = true, ["invalid element"] = false }) do
			with_caret(function(f)
				f.reads.AXSelectedTextRange = function() error(text) end
				local anchor, unanswered = f.caret.resolve(1, MAX)
				helpers.assert_nil(anchor)
				helpers.assert_eq(unanswered, want, text)
			end)
		end
	end)
end)

helpers.describe("ax_caret: reading a followed field again", function()
	helpers.it("returns the anchor and answered", function()
		with_caret(function(f)
			range_field(f, 5, { ["5:0"] = box(10, 20, 0, 18) })
			local anchor, unanswered = f.caret.of_element(1, f.element, MAX)
			helpers.assert_eq(anchor, { x = 10, y = 20, h = 18, type = "caret" })
			helpers.assert_eq(unanswered, false)
		end)
	end)

	helpers.it("tells an unanswered read from another failure, which it logs", function()
		for _, case in ipairs({ { UNANSWERED, true, 0 }, { "element is gone", false, 1 } }) do
			with_caret(function(f)
				f.reads.AXSelectedTextRange = function() error(case[1]) end
				local anchor, unanswered = f.caret.of_element(1, f.element, MAX)
				helpers.assert_nil(anchor)
				helpers.assert_eq(unanswered, case[2])
				helpers.assert_eq(f.errors, case[3])
			end)
		end
		with_caret(function(f)
			f.reads.AXSelectedTextRange = function() return nil, UNANSWERED end
			local _, unanswered = f.caret.of_element(1, f.element, MAX)
			helpers.assert_eq(unanswered, true)
			helpers.assert_eq(f.errors, 0)
		end)
	end)
end)

helpers.describe("ax_caret: which source is asked first", function()
	helpers.it("asks the line first once it answered, until the memory expires", function()
		with_caret(function(f)
			line_field(f, box(5, 6, 300, 18))
			f.caret.resolve(1, MAX)
			helpers.assert_eq(f.log[1][1], "AXSelectedTextRange", "the range is the default first source")
			for _, step in ipairs({ { 999, "AXInsertionPointLineNumber" }, { 999 + 1000, "AXSelectedTextRange" } }) do
				f.now, f.log = step[1], {}
				f.caret.of_element(1, f.element, MAX)
				helpers.assert_eq(f.log[1][1], step[2], "at " .. step[1])
			end
		end)
	end)

	helpers.it("keeps one memory per application and forgets it when nothing answers", function()
		with_caret(function(f)
			line_field(f, box(5, 6, 300, 18))
			f.caret.resolve(1, MAX)
			f.log = {}
			f.caret.of_element(2, f.element, MAX)
			helpers.assert_eq(f.log[1][1], "AXSelectedTextRange")
			f.reads.AXInsertionPointLineNumber = nil
			f.caret.of_element(1, f.element, MAX)
			f.log = {}
			f.caret.of_element(1, f.element, MAX)
			helpers.assert_eq(f.log[1][1], "AXSelectedTextRange")
		end)
	end)
end)

return true
