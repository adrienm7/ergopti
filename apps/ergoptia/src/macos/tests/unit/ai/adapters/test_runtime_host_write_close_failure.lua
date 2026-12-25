--- tests/unit/ai/adapters/test_bug_runtime_host_write_file_close_failure.lua

--- ==============================================================================
--- MODULE: Local Runtime Host Write Failure At Close
--- DESCRIPTION:
--- A buffered write reaches the disk when the file is closed: on a full volume
--- write() succeeds and close() reports the error. write_file() must answer
--- false then, or the caller runs a truncated file.
--- ==============================================================================

local helpers = require("tests.helpers")

local SCOPE = { "ai.adapters.runtime_host", "core.logger.engine.logger" }

helpers.describe("runtime host write failure", function()
	helpers.it("answers false when the bytes are lost at close", function()
		helpers.with_stub_scope(SCOPE, function()
			package.loaded["ai.adapters.runtime_host"] = nil
			local host = helpers.load_with_stubs("ai.adapters.runtime_host")
			local native = io.open
			io.open = function()
				return {
					write = function(self) return self end,
					close = function() return nil, "No space left on device", 28 end,
				}
			end
			local ran, written = pcall(host.write_file, "/full/volume/file", "content")
			io.open = native
			assert(ran, written)
			helpers.assert_eq(written, false)
		end)
	end)
end)

return true
