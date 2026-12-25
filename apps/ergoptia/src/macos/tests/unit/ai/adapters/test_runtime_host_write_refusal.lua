--- tests/unit/ai/adapters/test_runtime_host_write_refusal.lua

--- ==============================================================================
--- MODULE: Local Runtime Host Refused Write
--- DESCRIPTION:
--- write_file() answers false when write() refuses the bytes, even if the file
--- then closes cleanly, and it still closes that file.
--- ==============================================================================

local helpers = require("tests.helpers")

local SCOPE = { "ai.adapters.runtime_host", "core.logger.engine.logger" }

helpers.describe("runtime host refused write", function()
	helpers.it("answers false and closes the file when the write is refused", function()
		helpers.with_stub_scope(SCOPE, function()
			package.loaded["ai.adapters.runtime_host"] = nil
			local host = helpers.load_with_stubs("ai.adapters.runtime_host")
			local native, closed = io.open, 0
			io.open = function()
				return {
					write = function() return nil, "Input/output error", 5 end,
					close = function() closed = closed + 1; return true end,
				}
			end
			local ran, written = pcall(host.write_file, "/refusing/volume/file", "content")
			io.open = native
			assert(ran, written)
			helpers.assert_eq(written, false)
			helpers.assert_eq(closed, 1)
		end)
	end)
end)

return true
