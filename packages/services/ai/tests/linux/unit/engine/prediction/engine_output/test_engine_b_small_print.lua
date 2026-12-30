--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_small_print.lua

--- ==============================================================================
--- MODULE: Engine Requests, What They Leave Behind
--- DESCRIPTION:
--- A settled translation leaves nothing in flight, a finished API choice keeps
--- no memory once its owner let it go, the agent gives the model the real time
--- and keeps its consent while its dialog is open, and a restart waits for the
--- switch-on it could not cancel.
--- ==============================================================================

local helpers = require("tests.helpers")
local Offers = require("tests.support.ai.engine.output.offers_world")
local Runtime = require("tests.support.ai.engine.output.runtime_world")
local Agent = require("tests.support.ai.engine.output.agent_world")
local Core = require("tests.support.ai.engine.output.engine_core")

helpers.describe("engine requests: what they leave behind", function()
	helpers.it("a translation on offer leaves a settings transaction free to copy the engine", function()
		Offers.with_engine(nil, function(world)
			world.offer_translation()
			local owner = Core.settled_owner()
			helpers.assert_eq(world.engine.acquire_configuration(owner), true)
			helpers.assert_eq(world.engine.configuration_snapshot(owner), { enabled = true })
		end)
	end)

	helpers.it("a committed API choice is forgotten with its receipt", function()
		Runtime.with_engine({ prefs = { [Runtime.BACKEND] = "api" } }, function(world)
			local seen = setmetatable({}, { __mode = "k" })
			do
				local receipt = world.engine.begin_api_selection()
				helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), true)
				seen[receipt] = true
			end
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil((next(seen)))
		end)
	end)

	helpers.it("a restart is refused while a switch-on cannot be canceled", function()
		Runtime.with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.admission_cancel = false
			helpers.assert_eq(world.engine.init(world.options), false)
		end)
	end)

	helpers.it("the agent gives the model the computer's time", function()
		Agent.with_engine({ init = { now = false } }, function(world)
			local before = os.time()
			world.engine.agent_selection()
			local sent = tonumber(world.system2.chats[1].messages[1].content:match("now%-(%d+)"))
			helpers.assert_true(sent ~= nil and sent >= before and sent <= os.time(), "the time sent: " .. tostring(sent))
		end)
	end)

	helpers.it("the agent reads no mode during a pause", function()
		Agent.with_engine(nil, function(world)
			world.paused = true
			local reads = world.mode_reads
			helpers.assert_eq(world.engine.agent_selection(), false)
			helpers.assert_eq(world.mode_reads, reads)
		end)
	end)

	helpers.it("a model the manual agent misses stays on offer when the AI goes off in the dialog", function()
		Agent.with_engine(nil, function(world)
			local current
			package.loaded["ai.engine.ollama.local_model_offer"].handle = function(_, options)
				options.modal_observer("before", { ok = true })
				helpers.assert_eq(world.engine.disable(), true)
				current = options.current()
				return true, false
			end
			world.engine.agent_selection()
			world.system2.chats[1].on_done(nil, { reason = "model_missing", model = "smart", base_url = "http://ollama" })
			helpers.assert_eq(current, true)
		end)
	end)
end)
