--- tests/unit/ai/engine/prediction/settings/test_ollama_recovery_late_end.lua

--- ==============================================================================
--- MODULE: A Refused Start That Ends During The Next One
--- DESCRIPTION:
--- The first restart of the Ollama daemon was refused without saying how it
--- ended, and reports its end while the next restart is being asked for. That
--- report arms the retry; when the next restart is refused too, the armed retry
--- still owns the recovery, so what is on screen stays usable.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runtime = require("tests.support.ai.engine.prediction.engine_runtime_fixture")

helpers.describe("Ollama recovery: a refused start that ends during the next one", function()
	for _, case in ipairs({
		{ name = "refused", settles = false },
		{ name = "settled as failed, then refused", settles = true },
	}) do
		helpers.it("leaves its retry in charge when the next start is " .. case.name, function()
			Runtime.with_engine({}, function(world)
				world.show_answer("bonjour")
				world.on_start = function() return false end
				world.engine.on_ollama_daemon_exit()
				helpers.assert_eq(#world.timers, 1)
				-- The retry falls inside a pause: it is consumed and the recovery stays owed
				world.available = false
				world.timers[1].callback()
				helpers.assert_eq(#world.starts, 1)
				world.available = true
				world.on_start = function(request)
					world.starts[1].on_settled(false, "exited before publication")
					if case.settles then request.on_settled(false, "port busy") end
					return false
				end
				helpers.assert_eq(world.engine.is_visible(), true, "an armed retry owns the recovery")
				helpers.assert_eq(#world.starts, 2)
				helpers.assert_eq(#world.timers, 2, "one retry is armed for both")
				helpers.assert_eq(world.timers[2].live, true)
			end)
		end)
	end
end)
