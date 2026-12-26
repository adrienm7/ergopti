--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_agent_waiting.lua

--- ==============================================================================
--- MODULE: Engine Agent, Waiting Its Turn
--- DESCRIPTION:
--- How the automatic mode waits for its backend and gives way to other offers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")
local Agent = require("ai.engine.agent.agent")
local with_engine, MAIL, SENTENCE, TRIAGE, reach_system2 = World.with_engine, World.MAIL, World.SENTENCE, World.TRIAGE, World.reach_system2

helpers.describe("engine agent: waiting for a backend and for the screen", function()
	helpers.it("waits the rest of the minimum interval before System 2", function()
		with_engine({ mode = "auto", prefs = { ["llm.trigger.min_request_interval_ms"] = 800 } }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.scheduler.test.advance(0.3)
			world.system1.chats[1].on_done(TRIAGE)
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_true(world.logged("debug: Agent request waits 500 ms"))
			world.scheduler.test.advance(0.49)
			helpers.assert_eq(#world.system2.chats, 0)
			world.scheduler.test.advance(0.02)
			helpers.assert_eq(#world.system2.chats, 1)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
		end)
	end)

	helpers.it("waits even the last millisecond, or less, of the interval", function()
		for remaining, shown in pairs({ [1] = 1, [0.5] = 0 }) do
			with_engine({ mode = "auto" }, function(world)
				world.clock = 1000
				world.type(SENTENCE)
				world.pause()
				world.clock = 1500 - remaining
				world.system1.chats[1].on_done(TRIAGE)
				helpers.assert_eq(#world.system2.chats, 0, tostring(remaining))
				local _, timer = next(world.scheduler.pending)
				helpers.assert_eq(timer.at, world.scheduler.now + remaining / 1000)
				helpers.assert_true(world.logged("Agent request waits " .. shown .. " ms"))
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			world.clock = 1000
			world.type(SENTENCE)
			world.pause()
			world.clock = 1500
			world.system1.chats[1].on_done(TRIAGE)
			helpers.assert_eq(#world.system2.chats, 1, "the interval is over")
		end)
	end)

	helpers.it("a change made while the backend tells it is busy ends the wait at once", function()
		for index, close in ipairs({
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
			function(world) world.engine.shutdown_runtime() end, function(world) world.engine.withdraw() end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.system1.busy = true
				world.system1.on_busy = function() close(world) end
				world.type(SENTENCE)
				world.pause()
				helpers.assert_eq(world.scheduler.activeCount(), 0, "case " .. index)
				helpers.assert_eq(world.logged("Agent triage waits"), false)
			end)
		end
	end)

	helpers.it("System 2's request starts the next interval", function()
		with_engine({ mode = "auto", prefs = { ["llm.trigger.min_request_interval_ms"] = 3000 } }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.system1.chats[1].on_done("INTENT: none\nPROBABILITY: 1")
			world.type(SENTENCE .. " midi")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1, "the triage waits its turn")
			helpers.assert_true(world.logged("debug: Agent triage waits 2100 ms"))
			world.scheduler.test.advance(2.11)
			helpers.assert_eq(#world.system1.chats, 2)
		end)
	end)
end)

helpers.describe("engine agent: waiting for a backend and for the screen, part 2", function()
	helpers.it("waits while its backend is busy, at least the interval and the recheck delay", function()
		local recheck = require("core.timing.engine.timings").ms("llm", "backend_busy_recheck_ms")
		for _, interval in ipairs({ 0, recheck * 3 }) do
			with_engine({ mode = "auto", prefs = { ["llm.trigger.min_request_interval_ms"] = interval } }, function(world)
				world.system1.busy = true
				world.type(SENTENCE)
				world.pause()
				helpers.assert_eq(#world.system1.chats, 0)
				helpers.assert_true(world.logged(string.format("debug: Agent triage waits %d ms", math.max(interval, recheck))))
				world.scheduler.test.advance(math.max(interval, recheck) / 1000)
				helpers.assert_eq(#world.system1.chats, 0, "still busy")
				helpers.assert_eq(world.scheduler.activeCount(), 1)
				world.system1.busy = false
				world.scheduler.test.advance(math.max(interval, recheck) / 1000)
				helpers.assert_eq(#world.system1.chats, 1)
			end)
		end
	end)

	helpers.it("a module that cannot tell whether it is busy is asked at once", function()
		with_engine({ mode = "auto" }, function(world)
			world.system1.is_active = nil
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
		end)
	end)

	helpers.it("a keystroke or a configuration change ends the wait", function()
		with_engine({ mode = "auto" }, function(world)
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			world.engine.withdraw()
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			world.system1.busy = false
			world.scheduler.test.advance(10)
			helpers.assert_eq(#world.system1.chats, 0)
		end)
		for index, close in ipairs({
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
			function(world) world.engine.shutdown_runtime() end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.system1.busy = true
				world.type(SENTENCE)
				world.pause()
				close(world)
				world.system1.busy = false
				world.scheduler.test.advance(10)
				helpers.assert_eq(#world.system1.chats, 0, "case " .. index)
			end)
		end
	end)
end)

helpers.describe("engine agent: waiting for a backend and for the screen, part 3", function()
	helpers.it("a wait that cannot be armed is dropped and says so", function()
		for index, after in ipairs({
			function() return nil end, function() return { armed = false } end,
			function(_, fn) fn(); return { armed = true } end, function() return "handle" end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.system1.busy = true
				world.type(SENTENCE)
				world.scheduler.after = after
				world.pause()
				helpers.assert_true(world.logged("error: Agent triage could not wait for its backend"), "case " .. index)
				helpers.assert_eq(#world.system1.chats, 0)
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			local handle, cancelled = { armed = false }, {}
			world.system1.busy = true
			world.type(SENTENCE)
			world.scheduler.after = function() return handle end
			world.scheduler.cancel = function(timer) cancelled[#cancelled + 1] = timer; return true end
			world.pause()
			helpers.assert_eq(#cancelled, 1)
			helpers.assert_eq(cancelled[1], handle, "the unusable timer is retired")
		end)
	end)

	helpers.it("a stale wait neither sends nor discards the newer one", function()
		with_engine({ mode = "auto" }, function(world)
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			local _, old = next(world.scheduler.pending)
			world.type(SENTENCE .. " midi")
			local _, newer = next(world.scheduler.pending)
			world.system1.busy = false
			local late = 0
			world.scheduler.cancel = function(timer) if timer == old then late = late + 1 end return true end
			old.fn()
			helpers.assert_eq(#world.system1.chats, 0)
			helpers.assert_eq(newer.armed, true)
			helpers.assert_eq(late, 1, "the late timer is retired")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
			newer.fn()
			helpers.assert_eq(#world.system1.chats, 1, "a timer that already fired asks nothing")
		end)
	end)
end)

helpers.describe("engine agent: waiting for a backend and for the screen, part 4", function()
	helpers.it("another offer on screen stops the triage, its request and its answer", function()
		-- A manual agent offer fills the screen at three moments of the automatic flow.
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.engine.agent_selection()
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0, "while a manual request runs")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.engine.agent_selection()
			world.system2.chats[1].on_done(MAIL)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0, "while its offer is shown")
			helpers.assert_eq(world.offered(), "llm.agent.label.mail=Devis")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			world.engine.agent_selection()
			world.system1.busy = false
			world.scheduler.test.advance(5)
			helpers.assert_eq(#world.system1.chats, 0, "a wait that ends under an offer sends nothing")
			helpers.assert_true(world.logged("Agent triage not sent"))
		end)
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.engine.agent_selection()
			world.system1.chats[1].on_done(TRIAGE)
			world.scheduler.test.advance(5)
			helpers.assert_true(world.logged("Agent triage not followed"))
			helpers.assert_eq(world.logged("asking System 2"), false)
			helpers.assert_eq(#world.system2.chats, 1, "only the manual request")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.pause()
			world.system1.chats[1].on_done(TRIAGE)
			world.engine.agent_selection()
			world.scheduler.test.advance(5)
			helpers.assert_true(world.logged("Agent request not sent"))
			helpers.assert_eq(#world.system2.chats, 1)
		end)
		with_engine({ mode = "auto" }, function(world)
			reach_system2(world)
			world.engine.agent_selection()
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_true(world.logged("Agent actions not shown"))
			helpers.assert_eq(#world.engine.get_suggestions(), 0)
			helpers.assert_eq(world.shown.meta.profile, "<sg_actions.llm_agent_selection>")
		end)
	end)

	helpers.it("the automatic prediction does not stop it, and its actions replace that prediction", function()
		with_engine({ mode = "auto", prefs = { ["llm.models.selected"] = "ollama", ["llm.trigger.debounce_ms"] = 100,
			["llm.trigger.min_request_interval_ms"] = 0, ["llm.profiles.active"] = "basic",
			["llm.profiles.auto_profile_for_model"] = false } }, function(world)
			world.type(SENTENCE .. " ", { app_id = "mailer", focus = "win-1" })
			world.scheduler.test.advance(0.1)
			helpers.assert_true(#world.text.chats > 0, "the automatic prediction asked its own backend")
			helpers.assert_eq(world.engine.is_predicting(), true)
			world.scheduler.test.advance(0.81)
			helpers.assert_eq(#world.system1.chats, 1)
			world.system1.chats[1].on_done(TRIAGE)
			world.scheduler.test.advance(0.1)
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_eq(world.offered(), "llm.agent.label.mail=Devis")
			helpers.assert_true(world.logged("Agent actions replace the automatic prediction."))
			helpers.assert_true(world.text.cancels > 0, "the prediction in flight is withdrawn")
			world.engine.dismiss()
			helpers.assert_eq(world.recorded[1].accepted, false)
		end)
	end)
end)

helpers.describe("engine agent: waiting for a backend and for the screen, part 5", function()
	helpers.it("a single finished prediction is replaced too", function()
		with_engine({ mode = "auto", prefs = { ["llm.models.selected"] = "ollama", ["llm.trigger.debounce_ms"] = 100,
			["llm.trigger.min_request_interval_ms"] = 0, ["llm.profiles.active"] = "basic",
			["llm.profiles.auto_profile_for_model"] = false, ["llm.profiles.num_predictions"] = 1 } }, function(world)
			world.type(SENTENCE .. " ", { app_id = "mailer", focus = "win-1" })
			world.scheduler.test.advance(0.1)
			world.text.chats[1].on_done("avec Paul demain")
			helpers.assert_eq(#world.engine.get_suggestions(), 1)
			helpers.assert_eq(world.engine.is_predicting(), false)
			world.scheduler.test.advance(0.81)
			world.system1.chats[1].on_done(TRIAGE)
			world.scheduler.test.advance(0.1)
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_true(world.logged("Agent actions replace the automatic prediction."))
			helpers.assert_eq(world.offered(), "llm.agent.label.mail=Devis")
			helpers.assert_eq(world.offer_context.app_id, "mailer", "the metrics know where it was offered")
			helpers.assert_eq(world.offer_context.agent.source, "typing")
		end)
	end)

	helpers.it("without a prediction to replace, nothing is said to be replaced", function()
		with_engine({ mode = "auto" }, function(world)
			reach_system2(world)
			world.system2.chats[1].on_done(MAIL)
			helpers.assert_eq(world.logged("Agent actions replace"), false)
		end)
	end)
end)
