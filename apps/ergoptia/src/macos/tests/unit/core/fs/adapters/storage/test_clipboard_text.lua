--- tests/unit/core/fs/adapters/storage/test_clipboard_text.lua

--- ==============================================================================
--- MODULE: Clipboard Text Answers
--- DESCRIPTION:
--- The text the clipboard gives and takes, the markers of a temporary text, and
--- what is never shown, for each answer of the native pasteboard.
---
--- WHY:
--- A temporary text without its markers stays in a clipboard history, and a secret
--- read for display shows a password on the screen.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.clipboard_world")

local boom, answer = World.boom, World.answer
local TRANSIENT, CONCEALED = "org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"

helpers.describe("clipboard: a text", function()
	helpers.it("is read as it is, and nothing else is a text", function()
		World.with(function(clipboard, f)
			for _, case in ipairs({ { "é\n", "é\n" }, { "", "" }, { nil, nil }, { 5, nil }, { false, nil } }) do
				f.board.getContents = answer(case[1])
				helpers.assert_eq({ clipboard.read() }, { case[2] })
			end
			helpers.assert_eq(f.log(), {})
			f.board.getContents = boom
			helpers.assert_eq({ clipboard.read(), f.log() }, { nil, { "error read(): pasteboard error — boom" } })
		end)
	end)

	helpers.it("is written once the pasteboard said yes", function()
		World.with(function(clipboard, f)
			local given
			f.board.setContents = function(text) given = text; return true end
			helpers.assert_eq({ clipboard.write("héé") }, { true })
			helpers.assert_eq({ given, f.log() }, { "héé", { "debug write(): 5 char(s) written to clipboard" } })
			for _, case in ipairs({ { answer(false), "false" }, { answer(), "nil" }, { answer(1), "1" }, { boom, "boom" }, { function() error(true, 0) end, "true" } }) do
				f.board.setContents = case[1]
				helpers.assert_eq({ clipboard.write("x") }, { false })
				helpers.assert_eq(f.log(), { "error write(): pasteboard error — " .. case[2] })
			end
		end)
	end)

	helpers.it("that is temporary carries both markers, added to what was written", function()
		World.with(function(clipboard, f)
			local added = {}
			f.board.setContents = answer(true)
			f.board.writeDataForUTI = function(...) added[#added + 1] = { ... }; return true end
			local receipt = {}
			local written, returned = clipboard.write_transient("x", receipt)
			helpers.assert_eq({ written, rawequal(returned, receipt) }, { true, true })
			helpers.assert_eq(added, { { TRANSIENT, "", true }, { CONCEALED, "", true } })
			helpers.assert_eq({ clipboard.mark_transient(), #added }, { true, 4 })
			f.board.setContents = answer(false)
			helpers.assert_eq({ clipboard.write_transient("x"), #added }, { false, 4 })
			f.log()
			f.board.setContents = answer(true)
			for _, case in ipairs({ { answer(false), "false" }, { answer(1), "1" }, { boom, "boom" }, { function() error(true, 0) end, "true" } }) do
				f.board.writeDataForUTI = case[1]
				helpers.assert_eq({ clipboard.write_transient("x"), f.log()[2] },
					{ true, "warn Transient pasteboard marker " .. TRANSIENT .. " was not added (" .. case[2] .. ")." })
				helpers.assert_eq(clipboard.mark_transient(), false)
				f.log()
			end
		end)
	end)
end)

helpers.describe("clipboard: a text to display", function()
	--- Asks for the text while the types change after each look.
	local function display(text, ...)
		local looks, answers, reads = { ... }, nil, 0
		World.with(function(clipboard, f)
			f.board.allContentTypes = function() return table.remove(looks, 1)() end
			f.board.getContents = function() reads = reads + 1; return text end
			answers = { clipboard.read_for_display() }
		end)
		return answers, reads
	end
	local plain = answer({ { "public.text" }, {} })

	helpers.it("is given when nothing conceals it before and after", function()
		helpers.assert_eq(display("x", plain, plain), { "x" })
		helpers.assert_eq(display("x", answer({}), answer({})), { "x" })
		helpers.assert_eq(display("", plain, plain), { nil, "empty" })
		helpers.assert_eq(display(nil, plain, plain), { nil, "empty" })
	end)

	helpers.it("is not even read when it is concealed, and dropped when it became so", function()
		for _, marker in ipairs({ TRANSIENT, CONCEALED }) do
			local marked = answer({ { "public.text" }, { "public.text", marker } })
			local answers, reads = display("x", marked)
			helpers.assert_eq({ answers, reads }, { { nil, "concealed" }, 0 })
			helpers.assert_eq(display("x", plain, marked), { nil, "concealed" })
		end
		for _, unknown in ipairs({ boom, answer(), answer("text") }) do
			local answers, reads = display("x", unknown)
			helpers.assert_eq({ answers, reads }, { { nil, "unreadable" }, 0 })
			helpers.assert_eq(display("x", plain, unknown), { nil, "unreadable" })
		end
	end)
end)

return true
