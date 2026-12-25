--- tests/unit/platform/focus/atspi/watch/test_paste_watch.lua

--- ==============================================================================
--- MODULE: Paste Watch Tests
--- DESCRIPTION:
--- When the caret of the focused field proves that it took a paste: how far it
--- must go, from where, and when the field is asked for its caret at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local PasteWatch = require("platform.focus.atspi.paste_watch")

--- A watch over a field whose caret offset the test sets.
--- @param caret integer|nil
--- @return table watch, table field { caret, asked, taken }
local function watching(caret)
	local field = { caret = caret, asked = 0, taken = {} }
	return PasteWatch.new(function()
		field.asked = field.asked + 1
		return field.caret
	end, function(number) field.taken[#field.taken + 1] = number end), field
end

helpers.describe("paste watch: how far the caret goes", function()
	helpers.it("takes the paste at its whole length, once", function()
		local watch, field = watching(10)
		watch.announce(4, 3)
		watch.moved(12)
		helpers.assert_eq(field.taken, {}, "one character is missing")
		watch.moved(13)
		watch.moved(20)
		helpers.assert_eq({ field.taken, field.asked }, { { 4 }, 1 })
	end)

	helpers.it("counts from the lowest offset since the announcement", function()
		local watch, field = watching(10)
		watch.announce(1, 3)
		for _, offset in ipairs({ 9, 8, 9, 10 }) do watch.moved(offset) end
		helpers.assert_eq(field.taken, {})
		watch.moved(11)
		helpers.assert_eq(field.taken, { 1 })
	end)

	helpers.it("counts a new paste from where the last move left the caret", function()
		local watch, field = watching(10)
		watch.moved(30)
		watch.announce(2, 5)
		watch.moved(34)
		helpers.assert_eq({ field.taken, field.asked }, { {}, 0 }, "the caret was known: nobody was asked")
		watch.moved(35)
		helpers.assert_eq(field.taken, { 2 })
	end)

	helpers.it("forgets a paste announced before another", function()
		local watch, field = watching(0)
		watch.announce(1, 2)
		watch.announce(2, 4)
		watch.moved(3)
		helpers.assert_eq(field.taken, {})
		watch.moved(4)
		helpers.assert_eq(field.taken, { 2 })
	end)
end)

helpers.describe("paste watch: a caret nobody knew", function()
	helpers.it("starts at the first move", function()
		local watch, field = watching(nil)
		watch.announce(1, 2)
		watch.moved(50)
		helpers.assert_eq(field.taken, {}, "the first offset proves nothing")
		watch.moved(52)
		helpers.assert_eq(field.taken, { 1 })
	end)

	helpers.it("is asked when the focus comes back, once and only for a paste", function()
		local watch, field = watching(5)
		watch.focused()
		helpers.assert_eq(field.asked, 0, "no paste is awaited")
		watch.announce(1, 2)
		watch.focused()
		helpers.assert_eq(field.asked, 1, "the caret is known")
		watch.forget()
		field.caret = nil
		watch.focused()
		helpers.assert_eq({ field.asked, field.taken }, { 2, {} }, "the field could not say")
		field.caret = 90
		watch.focused()
		watch.focused()
		helpers.assert_eq({ field.asked, field.taken }, { 3, {} }, "the offset of the field before no longer counts")
		watch.moved(92)
		helpers.assert_eq(field.taken, { 1 })
	end)

	helpers.it("is forgotten with its field even when no paste is awaited", function()
		local watch, field = watching(7)
		watch.moved(40)
		watch.forget()
		watch.announce(1, 1)
		helpers.assert_eq(field.asked, 1)
		watch.moved(8)
		helpers.assert_eq(field.taken, { 1 })
	end)
end)
