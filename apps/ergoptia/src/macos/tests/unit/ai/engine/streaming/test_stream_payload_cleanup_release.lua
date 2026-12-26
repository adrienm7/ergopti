--- tests/unit/ai/engine/streaming/test_stream_payload_cleanup_release.lua

--- ==============================================================================
--- MODULE: Streaming Payload Cleanup Releases Settled Debts
--- DESCRIPTION:
--- A payload whose removal was refused is retained for retry. Once removed it is
--- released: the owner keeps nothing of it, prompt bytes included, for the rest
--- of the session.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The receipt a cleanup operation retires.
local function receipt_of(cleanup)
	for index = 1, 4 do
		local name, value = debug.getupvalue(cleanup, index)
		if name == "receipt" then return value end
	end
	error("the cleanup operation holds no receipt")
end

helpers.describe("streaming payload cleanup after a retried removal", function()
	helpers.it("keeps nothing of the settled payload", function()
		helpers.with_fresh_modules({ "core.fs.adapters.file_system", "ai.engine.api.stream_payload_cleanup" }, function()
			local refused = true
			package.loaded["core.fs.adapters.file_system"] = {
				classify_no_follow = function() return { mode = "file", dev = 1, ino = 2 }, "ok" end,
				remove_if_unchanged = function() return not refused end,
			}
			local logger = helpers.make_logger_stub()
			local registry = require("ai.engine.api.stream_payload_cleanup").new(logger, "fixture")
			local cleanup = registry.capture("/owned/payload", function() return nil end, { dev = 1, ino = 2 }, "prompt")
			local held = setmetatable({ receipt_of(cleanup) }, { __mode = "v" })
			helpers.assert_eq(cleanup(), false)
			refused = false
			helpers.assert_eq(registry.settle_pending(), true)
			cleanup = nil
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(held[1])
			helpers.assert_eq(registry.settle_pending(), true)
		end)
	end)
end)

return true
