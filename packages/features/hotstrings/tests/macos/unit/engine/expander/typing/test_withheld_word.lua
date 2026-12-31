--- tests/unit/hotstrings/engine/expander/typing/test_withheld_word.lua

--- ==============================================================================
--- MODULE: Last Word Of A Field Nobody Classified
--- DESCRIPTION:
--- Text typed in a field that may be a password is never offered as the last
--- word typed, also after Escape, which leaves that text where it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")

local ESCAPE, HOME = 53, 115

local function unclassified(w)
	w.secure, w.window_mode = nil, true
end

local function classified(w)
	w.secure, w.window_mode = false, false
end

helpers.describe("last word typed after an unclassified field (typed-word-escape)", function()
	helpers.it("offers nothing of it after Escape", function()
		World.with(function(w)
			unclassified(w)
			w.type("hunter2")
			helpers.assert_nil(w.keymap.last_typed_word())
			w.down(ESCAPE, "\27")
			helpers.assert_nil(w.keymap.last_typed_word())
			classified(w)
			w.type("x")
			helpers.assert_nil(w.keymap.last_typed_word())
		end)
	end)

	helpers.it("offers the words typed once the text is left behind", function()
		World.with(function(w)
			unclassified(w)
			w.type("hunter2")
			w.down(ESCAPE, "\27")
			w.down(HOME, "")
			classified(w)
			w.type("plain")
			helpers.assert_eq(w.keymap.last_typed_word(), "plain")
		end)
	end)
end)
