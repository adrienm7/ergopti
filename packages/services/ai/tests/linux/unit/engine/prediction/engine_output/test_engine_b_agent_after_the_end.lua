--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_agent_after_the_end.lua

--- ==============================================================================
--- MODULE: Engine Agent, After The End
--- DESCRIPTION:
--- The automatic agent works on its own, so nothing would tell the user it went
--- on: once the engine closed or a settings transaction holds it, no pause, no
--- wait, no triage and no answer reads the settings, asks a model or offers an
--- action. A restart interrupted by one of its own steps goes no further.
--- ==============================================================================

local helpers = require("tests.helpers")
local Agent = require("tests.support.ai.engine.output.agent_world")
local Runtime = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")

local AUTO = { mode = "auto" }
local ENDINGS = { ["a settings transaction"] = Core.CLOSINGS[1], ["the shutdown"] = Core.CLOSINGS[2] }

--- What an engine that ended may no longer do, counted from now on.
--- @return function seen Answers what happened since.
local function watch(world)
	world.logs, world.notices, world.shown = {}, {}, nil
	local reads, one, two = world.mode_reads or 0, #world.system1.chats, #world.system2.chats
	local checks, timers = 0, world.scheduler.next_id
	world.on_guard = function() checks = checks + 1 end
	return function()
		return { (world.mode_reads or 0) - reads, #world.system1.chats - one, #world.system2.chats - two, checks,
			world.scheduler.next_id - timers, #world.logs, #world.notices, #world.offers, world.shown }
	end
end

local NOTHING = { 0, 0, 0, 0, 0, 0, 0, 0 }

helpers.describe("engine agent: what comes back after the end", function()
	for ending, finish in pairs(ENDINGS) do
		for name, out in pairs({
			["a triage"] = function(world)
				world.type(Agent.SENTENCE)
				world.pause()
				return function() world.system1.chats[1].on_done(Agent.TRIAGE) end
			end,
			["a failed triage"] = function(world)
				world.type(Agent.SENTENCE)
				world.pause()
				return function() world.system1.chats[1].on_done(nil, "HTTP 500") end
			end,
			["the actions of a typed sentence"] = function(world)
				Agent.reach_system2(world)
				return function() world.system2.chats[1].on_done(Agent.MAIL) end
			end,
			["the actions of a selection"] = function(world)
				world.engine.agent_selection()
				return function() world.system2.chats[1].on_done(Agent.MAIL) end
			end,
			["the command the user typed"] = function(world)
				world.hold_answer = true
				world.engine.agent_command()
				return function() world.dialogs[1].answer("Appelle Paul") end
			end,
		}) do
			helpers.it("ignores " .. name .. " after " .. ending, function()
				Agent.with_engine(AUTO, function(world)
					local back = out(world)
					finish(world)
					local seen = watch(world)
					back()
					helpers.assert_eq(seen(), NOTHING)
				end)
			end)
		end
	end

	helpers.it("lets a typing pause end quietly inside a settings transaction", function()
		Agent.with_engine(AUTO, function(world)
			world.type(Agent.SENTENCE)
			ENDINGS["a settings transaction"](world)
			local seen = watch(world)
			world.pause()
			helpers.assert_eq(seen(), NOTHING)
		end)
	end)
end)

helpers.describe("engine agent: an end inside a step of its own", function()
	for ending, finish in pairs(ENDINGS) do
		helpers.it("asks no backend whether it is busy when " .. ending .. " comes with the model's settings", function()
			Agent.with_engine(AUTO, function(world)
				world.type(Agent.SENTENCE)
				local asked = 0
				world.system1.on_busy = function() asked = asked + 1 end
				world.on_target = function(system) if system == "system2" then world.on_target = nil; finish(world) end end
				world.pause()
				helpers.assert_eq({ asked, #world.system1.chats, world.scheduler.activeCount() }, { 0, 0, 0 })
			end)
		end)

		helpers.it("waits for no busy backend when " .. ending .. " comes with its answer", function()
			Agent.with_engine(AUTO, function(world)
				world.type(Agent.SENTENCE)
				world.system1.busy = true
				world.system1.on_busy = function() world.system1.on_busy = nil; finish(world) end
				world.pause()
				helpers.assert_eq({ #world.system1.chats, world.scheduler.activeCount() }, { 0, 0 })
			end)
		end)

		helpers.it("arms no pause when " .. ending .. " comes with the agent's settings", function()
			Agent.with_engine(AUTO, function(world)
				world.on_config = function() world.on_config = nil; finish(world) end
				world.type(Agent.SENTENCE)
				helpers.assert_eq(world.scheduler.next_id, 0)
			end)
		end)
	end
end)

helpers.describe("engine runtime: a step of a restart or a download that ends the engine", function()
	for ending, finish in pairs(ENDINGS) do
		helpers.it("cancels no switch-on once " .. ending .. " came as the runtime stopped", function()
			Runtime.with_engine({ enabled = false }, function(world)
				world.engine.enable()
				local cancels
				local warmup = package.loaded["ai.engine.local_servers.warmup"]
				local stop = warmup.stop
				warmup.stop = function()
					warmup.stop = stop
					finish(world)
					-- A shutdown cancels it once itself: only what follows counts
					cancels = world.admission_cancels
					return true
				end
				helpers.assert_eq(world.engine.init(world.options), false)
				helpers.assert_eq(world.admission_cancels, cancels)
			end)
		end)

		helpers.it("reads no profile once " .. ending .. " came as the switch-on was canceled", function()
			Runtime.with_engine({ enabled = false }, function(world)
				world.engine.enable()
				local starts = 0
				world.profiles.init = function() starts = starts + 1; return true end
				world.on_admission_cancel = function() world.on_admission_cancel = nil; finish(world) end
				helpers.assert_eq(world.engine.init(world.options), false)
				helpers.assert_eq(starts, 0)
			end)
		end)

		helpers.it("tells nobody of a download when " .. ending .. " came as its model was selected", function()
			Runtime.with_engine(nil, function(world)
				local answers = {}
				world.engine.download_model("m2", "M2", function(...) answers[#answers + 1] = { ... } end)
				world.on_set_model = function() finish(world) end
				world.downloads[1].on_done(true, "m2")
				helpers.assert_eq(answers, {})
			end)
		end)
	end
end)
