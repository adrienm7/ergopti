--- tests/unit/metrics/engine/lifecycle/test_host_signature_release.lua

--- ==============================================================================
--- MODULE: What The Host Signature Keeps Once It Is Settled
--- DESCRIPTION:
--- The start that waited for the signature holds the whole engine: once called, it
--- must not be held for the rest of the session.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNERS = { "metrics.engine.capture.host_signature", "core.logger.engine.logger",
	"core.process.adapters.shell_runner", "core.timing.engine.deferred_work" }

helpers.describe("a settled host signature", function()
	helpers.it("lets go of the start that waited for it", function()
		helpers.with_fresh_modules(OWNERS, function()
			local answer
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			package.loaded["core.process.adapters.shell_runner"] = { run = function(_, _, done) answer = done end }
			package.loaded["core.timing.engine.deferred_work"] = { after = function() return true end }
			local module = require("metrics.engine.capture.host_signature")
			local waiting, woken = setmetatable({}, { __mode = "v" }), {}
			do
				local engine = {}
				waiting[1] = engine
				module.prefetch(function() engine.started = true; woken[1] = true end)
			end
			answer(true, '  "IOPlatformUUID" = "ABCDEFGH"')
			helpers.assert_eq({ module.value(), woken[1] }, { "ABCDEFGH", true })
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(waiting[1], "the start is still held")
		end)
	end)
end)
