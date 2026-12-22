--- _shared/tests/lua/hotstrings/editor_requests_contract.lua

--- ==============================================================================
--- MODULE: Personal Hotstring Editor Requests Contract
--- DESCRIPTION:
--- Runs on macOS and Linux over the shared answer to what the personal
--- hotstring editor asks its host (hotstrings/engine/editor/requests.lua).
--- ==============================================================================

local M = {}

function M.run(helpers)
	package.loaded["hotstrings.engine.editor.requests"] = nil
	local Requests = require("hotstrings.engine.editor.requests")

	--- Sends one request to a host whose clipboard answers `text`, `reason`.
	local function ask(action, data, text, reason)
		local pushed, reads = {}, 0
		local handled = Requests.handle({
			push = function(name, payload) pushed[#pushed + 1] = { name, payload } end,
			read_clipboard = function() reads = reads + 1; return text, reason end,
		}, action, data)
		return pushed, handled, reads
	end

	helpers.describe("personal hotstring editor: clipboard of a new hotstring", function()
		helpers.it("answers the text, counted in characters", function()
			local pushed, handled = ask("new_clipboard", { max_chars = 3 }, "é★é")
			helpers.assert_true(handled)
			helpers.assert_eq(pushed, { { "newEntryClipboard", { ok = true, text = "é★é" } } })
		end)

		helpers.it("says why there is none, and never the text", function()
			for _, case in ipairs({
				{ nil, "concealed", "concealed" }, { nil, "unreadable", "unreadable" }, { "", nil, "empty" },
				{ nil, nil, "empty" }, { "abcd", nil, "too_long" }, { "a\255", nil, "unreadable" },
			}) do
				local pushed = ask("new_clipboard", { max_chars = 3 }, case[1], case[2])
				helpers.assert_eq(pushed, { { "newEntryClipboard", { ok = false, reason = case[3] } } })
			end
		end)

		helpers.it("refuses a request without its limit before reading anything", function()
			for _, data in ipairs({ {}, { max_chars = "9" }, { max_chars = 0 }, false }) do
				local pushed, _, reads = ask("new_clipboard", data, "secret")
				helpers.assert_eq(pushed[1][2], { ok = false, reason = "bad_request" })
				helpers.assert_eq(reads, 0)
			end
		end)

		helpers.it("leaves every other message to the bridge", function()
			local pushed, handled = ask("save", {}, "text")
			helpers.assert_eq(handled, false)
			helpers.assert_eq(#pushed, 0)
		end)
	end)
end

return M
