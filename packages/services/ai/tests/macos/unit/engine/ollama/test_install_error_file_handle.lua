--- tests/unit/ai/engine/ollama/test_install_error_file_handle.lua

--- ==============================================================================
--- MODULE: Ollama Install Error Data File Handle
--- DESCRIPTION:
--- The shared install-error data is read once and its file closed: a handle
--- left open would stay with the driver until it quits.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("Ollama install error data file", function()
	helpers.it("is closed once read", function()
		helpers.with_fresh_modules({ "ai.engine.ollama.install_error_messages" }, function()
			local Messages = require("ai.engine.ollama.install_error_messages")
			local open, handles = io.open, {}
			io.open = function(...)
				local handle, reason = open(...)
				handles[#handles + 1] = handle
				return handle, reason
			end
			local ok, err = pcall(Messages.for_evidence, "phase=install reason=install_disk_full")
			io.open = open
			helpers.assert_true(ok, tostring(err))
			helpers.assert_true(#handles > 0)
			for _, handle in ipairs(handles) do helpers.assert_eq(io.type(handle), "closed file") end
		end)
	end)
end)
