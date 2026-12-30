--- tests/unit/ai/engine/remote_api/test_remote_cleanup_admits_no_read.lua

--- ==============================================================================
--- MODULE: No Key Read During a Stop (macOS)
--- DESCRIPTION:
--- A stop, a pause and a resume cancel the pending Keychain reads. A key asked
--- for while one of those cancellations still runs is refused at once: it
--- neither joins the read being canceled nor starts another beside it. The next
--- request reads the key.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

helpers.describe("remote key read: asked for during a cancellation", function()
	for _, action in ipairs({ "stop_warmup", "pause_warmup", "resume_warmup" }) do
		helpers.it("is refused while " .. action .. " cancels the pending read", function()
			World.with(nil, function(world)
				world.select(Cases.entry("a", "keychain:a"))
				Cases.resolve(world)
				local inner
				world.reads[1].on_cancel = function() inner = Cases.resolve(world) end
				helpers.assert_eq(world.remote[action](), true)
				Cases.assert_refused(inner, "resolver_quiesced")
				helpers.assert_eq(#world.reads, 1, "no read beside the canceled one")
				local after = Cases.resolve(world)
				helpers.assert_eq(#world.reads, 2, "the next request reads the key")
				world.reads[2].done(true, "clear")
				helpers.assert_eq(after.answers[1].token, "clear")
			end)
		end)
	end
end)

return true
