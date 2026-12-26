--- tests/unit/shortcuts/engine/text_actions/wrap/test_plain_paste_non_text_clipboard.lua

--- ==============================================================================
--- MODULE: Plain Paste With No Text On The Clipboard
--- DESCRIPTION:
--- A clipboard holding only an image or a file has no plain-text flavor. The
--- plain paste must not replace it with an empty string before sending Cmd+V,
--- which would delete the user's selection.
--- ==============================================================================

local helpers = require("tests.helpers")
local Destination = require("tests.support.core.text_destination_receipt")
local with_sender = require("tests.support.core.text_sender_fixture")

helpers.describe("plain paste of a clipboard without text", function()
	helpers.it("never writes an empty string over an image before Cmd+V", function()
		helpers.with_stub_scope({
			"hotstrings.engine.expander.utils",
			"shortcuts.engine.actions.text", "shortcuts.engine.actions.text_continuation",
			"shortcuts.engine.actions.text_dispatch", "shortcuts.engine.actions.text_transform_grace",
		}, function()
			with_sender(function(f)
				local board = f.hs_overrides.pasteboard
				board.getContents = function() return f.clipboard()["public.utf8-plain-text"] end
				hs.pasteboard.getContents = board.getContents
				package.loaded["core.fs.engine.paths"] = { shared = function() return nil end }
				package.loaded["core.timing.engine.timings"] = { sec = function() return 0.01 end }
				Destination.install()
				assert(board.writeAllData({ ["public.png"] = "PNG BYTES" }) == true)
				local text_writes, write = 0, board.setContents
				board.setContents = function(value)
					text_writes = text_writes + 1
					return write(value)
				end
				hs.pasteboard.setContents = board.setContents
				local text = require("shortcuts.engine.actions.text")

				text.paste_as_plain_text()
				helpers.assert_eq(text_writes, 0, "an image clipboard must not be overwritten with text")
				helpers.assert_eq(f.clipboard(), { ["public.png"] = "PNG BYTES" })
				text.pause_text_actions()
				f.finish_broker()
			end)
		end)
	end)
end)
