--- tests/unit/hotstrings/engine/expander/owners/test_typed_word_leave_in_place.lua

--- ==============================================================================
--- MODULE: Leaving the Last Word in Place
--- DESCRIPTION:
--- The caret leaves the last word while the buffer keeps its text: a word that
--- may be a password must still never be proposed for a new hotstring.
--- ==============================================================================

local helpers = require("tests.helpers")

local Owner = require("hotstrings.engine.catalogue.typed_word_owner")

local function memory()
	local record = {}
	record.leave = function(_, ...) record[#record + 1] = { ... } end
	return record
end

helpers.describe("last word typed: the caret leaves, the buffer stays", function()
	helpers.it("keeps a withheld text withheld afterwards", function()
		local kept = memory()
		local state = { typed_word = kept, buffer = "secret", llm_private_mark = "", last_typed_sec = 2,
			typed_word_withheld = true, longer_over = {}, longer_wait = {} }
		Owner.leave_in_place(state, "elsewhere")
		helpers.assert_eq(kept[1], { "", true, "elsewhere", 2000 })
		helpers.assert_eq(state.typed_word_withheld, true)
		helpers.assert_nil(state.longer_over)
		helpers.assert_eq(state.buffer, "secret")
		Owner.leave_in_place(state, "here")
		helpers.assert_eq(kept[2], { "", true, "here", 2000 })
	end)

	helpers.it("points at the caller that attached a second memory", function()
		local ok, message = pcall(function() Owner.attach({ typed_word = memory() }) end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(message), "test_typed_word_leave_in_place.lua:")
	end)
end)
