--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_model_offer_window.lua

--- ==============================================================================
--- MODULE: The Reset Window Of The Missing-Model Dialog
--- DESCRIPTION:
--- The dialog's focus restoration may reset the engine once without revoking
--- the consent; the window for that reset closes when the dialog reports it is
--- done, whether or not a reset happened in it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")

local OK = { ok = true }

helpers.describe("engine: the missing-model dialog's own reset", function()
	helpers.it("has no window left once the dialog is done", function()
		World.with_engine(nil, function(world)
			local seen = {}
			package.loaded["ai.engine.ollama.local_model_offer"].handle = function(_, options)
				seen.before_dialog = options.current()
				options.modal_observer("before", OK)
				options.modal_observer("after", OK)
				seen.after_dialog = options.current()
				world.engine.cancel()
				seen.after_reset = options.current()
				return true, true
			end
			world.engine.agent_selection()
			world.system2.chats[1].on_done(nil, { reason = "model_missing", model = "smart", base_url = "http://ollama" })
			helpers.assert_eq(seen, { before_dialog = true, after_dialog = true, after_reset = false })
		end)
	end)
end)
