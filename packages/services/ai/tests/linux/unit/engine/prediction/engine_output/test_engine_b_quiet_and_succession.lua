--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_quiet_and_succession.lua

--- ==============================================================================
--- MODULE: Engine Runtime, What Is Still Running
--- DESCRIPTION:
--- Each thing the AI has running holds a settings snapshot back on its own, a
--- repair started while the previous one is canceled stays known, and the end
--- of a download nobody waits for anymore is told to nobody.
--- ==============================================================================

local helpers = require("tests.helpers")
local Agent = require("tests.support.ai.engine.output.agent_world")
local Offers = require("tests.support.ai.engine.output.offers_world")
local Runtime = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")

local AUTO = { mode = "auto" }

--- The snapshot a settings transaction could take right now, without quieting anything.
local function snapshot(world)
	local owner = Core.settled_owner()
	helpers.assert_eq(world.engine.acquire_configuration(owner), true)
	return world.engine.configuration_snapshot(owner)
end

helpers.describe("engine runtime: what is still running", function()
	for name, start in pairs({
		["the agent's typing pause"] = function(world) world.type(Agent.SENTENCE) end,
		["the agent's triage"] = function(world)
			world.type(Agent.SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
		end,
	}) do
		helpers.it("copies nothing over " .. name, function()
			Agent.with_engine(AUTO, function(world)
				start(world)
				helpers.assert_nil(snapshot(world))
			end)
		end)
	end

	helpers.it("copies nothing before a backend that answered was quieted", function()
		Offers.with_engine(nil, function(world)
			world.offer(1)
			helpers.assert_nil(snapshot(world))
		end)
	end)

	helpers.it("teaches the agent nothing about actions dismissed before they were shown", function()
		Agent.with_engine(AUTO, function(world)
			Agent.reach_system2(world)
			local I18n = package.loaded["core.i18n.engine.i18n"]
			local get = I18n.get
			I18n.get = function(key)
				if key:find(".label.", 1, true) then I18n.get = get; world.engine.dismiss() end
				return get(key)
			end
			world.system2.chats[1].on_done(Agent.MAIL)
			helpers.assert_eq(world.recorded, {})
		end)
	end)

	helpers.it("keeps the repair started while the previous one was canceled", function()
		Runtime.with_engine({ enabled = false }, function(world)
			local first, second = world.request, { cancelled = 0 }
			function second:cancel() self.cancelled = self.cancelled + 1; return true end
			function second:is_settled() return true end
			function second:on_result() end
			function first:cancel()
				world.request = second
				world.start_repair()
				return true
			end
			world.start_repair()
			helpers.assert_eq(world.engine.cancel(), false)
			helpers.assert_eq({ #world.starts, second.cancelled }, { 2, 0 })
			helpers.assert_nil(world.engine.cancel())
			helpers.assert_eq(second.cancelled, 1, "the newer repair can still be canceled")
		end)
	end)

	helpers.it("tells nobody that a download failed once another model was chosen", function()
		Runtime.with_engine(nil, function(world)
			local answers = {}
			world.engine.download_model("m2", "M2", function(...) answers[#answers + 1] = { ... } end)
			helpers.assert_eq(world.engine.set_model("m3"), true)
			world.downloads[1].on_done(false, "m2")
			helpers.assert_eq(answers, {})
		end)
	end)
end)
