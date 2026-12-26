--- tests/unit/shortcuts/engine/text_actions/wrap/test_plain_paste_non_text_clipboard.lua

--- ==============================================================================
--- MODULE: Plain Paste With No Text On The Clipboard
--- DESCRIPTION:
--- A clipboard holding only an image or a file has no plain-text flavor. The
--- plain paste must not replace it with an empty string before sending Cmd+V,
--- which would delete the user's selection.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

helpers.describe("plain paste of a clipboard without text", function()
	helpers.it("refuses, says why and leaves the image alone", function()
		World.run({ clipboard = { ["public.png"] = "PNG BYTES" } }, function(world)
			helpers.assert_eq(world.text.paste_as_plain_text(), false)
			helpers.assert_eq(world.calls.set, 0, "an image clipboard must not be overwritten with text")
			helpers.assert_eq(world.clipboard, { ["public.png"] = "PNG BYTES" })
			helpers.assert_eq(#world.pasted, 0)
			helpers.assert_eq(world.text.has_pending_text_action(), false)
			helpers.assert_true(World.logged(world, "warn", "the clipboard holds no text"))
		end)
	end)
end)
