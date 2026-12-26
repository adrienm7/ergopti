--- tests/unit/ai/engine/warmup/test_controller_scheduling.lua

--- ==============================================================================
--- MODULE: Warmup Controller Admission And Intent
--- DESCRIPTION:
--- When a warmup request is admitted, when it is only remembered, and how a pause
--- gives it back. The return value is what the callers commit on, so every refusal
--- and every deliberate no-op is asserted with it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.warmup_world_fixture")

helpers.describe("warmup controller initialization", function()
	helpers.it("refuses incomplete dependencies and stays open for a valid set", function()
		World.run(function(controller, world)
			local ports = world.ports
			for _, bad in ipairs({
				false, "ports", {}, { core_llm = ports.core_llm }, { get_llm_enabled = ports.get_llm_enabled },
				{ core_llm = ports.core_llm, get_llm_enabled = true },
				{ core_llm = "core", get_llm_enabled = ports.get_llm_enabled },
			}) do helpers.assert_eq(controller.init(bad), false) end
			helpers.assert_eq(World.errors(world), 7)
			helpers.assert_eq(controller.schedule_warmup_with_retry("early"), false)
			helpers.assert_eq(controller.defer_to_resume("early"), false)
			helpers.assert_eq(controller.resume_warmup(), true, "a refused intent must not be replayed")
			helpers.assert_eq(controller.stop(), true)
			helpers.assert_eq(world.delays, {})
			helpers.assert_eq(controller.init(ports), true)
			helpers.assert_eq(controller.schedule_warmup_with_retry("ready"), true)
		end, { uninitialized = true })
	end)

	helpers.it("accepts the active dependencies again and refuses any other", function()
		World.run(function(controller, world)
			helpers.assert_eq(controller.init({ core_llm = world.ports.core_llm,
				get_llm_enabled = world.ports.get_llm_enabled }), true)
			helpers.assert_eq(controller.init({ core_llm = world.ports.core_llm,
				get_llm_enabled = function() return false end }), false)
			helpers.assert_eq(controller.init({ core_llm = {},
				get_llm_enabled = world.ports.get_llm_enabled }), false)
			helpers.assert_eq(controller.schedule_warmup_with_retry("test"), true)
			world.fire()
			helpers.assert_eq(#world.warmed, 1, "the first dependencies must stay active")
		end)
	end)
end)

helpers.describe("warmup controller admission", function()
	helpers.it("cancels the running chain when the AI is disabled", function()
		for _, disabled in ipairs({ false, 1 }) do
			World.run(function(controller, world)
				controller.schedule_warmup_with_retry("first")
				world.enabled = disabled
				helpers.assert_eq(controller.schedule_warmup_with_retry("disabled"), true)
				helpers.assert_eq(#world.delays, 1)
				helpers.assert_eq(world.cancels, { world.handles[1] })
				world.enabled = true
				world.fire(1)
				helpers.assert_eq(world.warmed, {}, "the disabled chain must not fire")
			end)
		end
	end)

	helpers.it("reports a disabled schedule whose old timer refuses to stop", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("first")
			world.enabled = false
			world.cancel_answer = function() return false end
			helpers.assert_eq(controller.schedule_warmup_with_retry("disabled"), false)
		end)
	end)

	helpers.it("leaves the running chain alone when a request cannot be evaluated", function()
		for _, broken in ipairs({ "gate", "model" }) do
			World.run(function(controller, world)
				controller.schedule_warmup_with_retry("first")
				local resolve = world.core.get_current_model
				if broken == "gate" then world.enabled = function() error("no gate") end
				else world.core.get_current_model = function() error("no model") end end
				helpers.assert_eq(controller.schedule_warmup_with_retry("second"), false, broken)
				helpers.assert_eq(World.errors(world), 1, broken)
				world.enabled, world.core.get_current_model = true, resolve
				helpers.assert_eq(controller.retry_deferred_warmup("identity"), true)
				helpers.assert_eq(#world.delays, 1, "a failed evaluation defers nothing")
				world.fire(1)
				helpers.assert_eq(#world.warmed, 1, broken)
			end)
		end
	end)

	helpers.it("replaces the running chain with one new chain", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("first")
			helpers.assert_eq(controller.schedule_warmup_with_retry("second"), true)
			helpers.assert_eq(world.delays, { 0.5, 0.5 })
			helpers.assert_eq(world.handles[1].timer, nil)
			world.fire(1)
			helpers.assert_eq(world.warmed, {})
			world.fire(2)
			helpers.assert_eq(#world.warmed, 1)
		end)
	end)

	helpers.it("gives way when a dependency changed the chain while it was asked", function()
		for _, name in ipairs({ "gate", "model" }) do
			for _, raises in ipairs({ false, true }) do
				World.run(function(controller, world)
					local function interfere()
						controller.stop()
						world.before = World.errors(world)
						if raises then error("late") end
						return "org/model"
					end
					if name == "gate" then world.enabled = function() interfere(); return true end
					else world.core.get_current_model = interfere end
					helpers.assert_eq(controller.schedule_warmup_with_retry("test"), false)
					helpers.assert_eq(world.delays, {})
					helpers.assert_eq(world.asked, name == "model" and { "get_current_model" } or {})
					if name == "model" then
						helpers.assert_eq(World.errors(world), world.before, "a superseded request is no failure")
					end
				end)
			end
		end
	end)
end)

helpers.describe("warmup deferred until the model is known", function()
	--- Asks for a warmup while no model is resolved.
	local function deferred(callback)
		World.run(function(controller, world)
			world.core.get_current_model = function() return "" end
			helpers.assert_eq(controller.schedule_warmup_with_retry("api switch"), true)
			helpers.assert_eq(world.delays, {})
			callback(controller, world, function()
				world.core.get_current_model = function() return "remote/model" end
			end)
		end)
	end

	helpers.it("replays the request once the identity is published, and only once", function()
		deferred(function(controller, world, publish)
			publish()
			helpers.assert_eq(controller.retry_deferred_warmup("restore"), true)
			helpers.assert_eq(world.delays, { 0.5 })
			helpers.assert_eq(controller.retry_deferred_warmup("restore"), true)
			helpers.assert_eq(world.delays, { 0.5 })
		end)
	end)

	helpers.it("stays deferred while the identity is still missing", function()
		for _, model in ipairs({ "", false, 7 }) do
			deferred(function(controller, world, publish)
				world.core.get_current_model = function() return model end
				helpers.assert_eq(controller.retry_deferred_warmup("too early"), true)
				helpers.assert_eq(world.delays, {})
				publish()
				controller.retry_deferred_warmup("restore")
				helpers.assert_eq(world.delays, { 0.5 })
			end)
		end
	end)

	helpers.it("reports a replay that could not be scheduled", function()
		deferred(function(controller, world, publish)
			publish()
			world.after = function() return nil, false end
			helpers.assert_eq(controller.retry_deferred_warmup("restore"), false)
		end)
	end)

	helpers.it("forgets the request when the AI is disabled or the warmup stopped", function()
		for _, forget in ipairs({ "disable", "stop" }) do
			deferred(function(controller, world, publish)
				if forget == "stop" then controller.stop() else
					world.enabled = false
					controller.schedule_warmup_with_retry("disabled")
					world.enabled = true
				end
				publish()
				helpers.assert_eq(controller.retry_deferred_warmup("restore"), true)
				helpers.assert_eq(world.delays, {}, forget)
			end)
		end
	end)
end)

helpers.describe("warmup across a script pause", function()
	helpers.it("rearms a chain that was running, once", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("test")
			helpers.assert_eq(controller.pause_warmup(), true)
			helpers.assert_eq(world.handles[1].timer, nil)
			helpers.assert_eq(controller.resume_warmup(), true)
			helpers.assert_eq(world.delays, { 0.5, 0.5 })
			helpers.assert_eq(controller.resume_warmup(), true)
			helpers.assert_eq(#world.delays, 2)
		end)
	end)

	helpers.it("stays quiet after a pause that interrupted nothing", function()
		World.run(function(controller, world)
			helpers.assert_eq(controller.pause_warmup(), true)
			helpers.assert_eq(controller.resume_warmup(), true)
			helpers.assert_eq(world.delays, {})
		end)
	end)

	helpers.it("keeps the interrupted chain across a second pause", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("test")
			controller.pause_warmup()
			controller.pause_warmup()
			controller.resume_warmup()
			helpers.assert_eq(#world.delays, 2)
		end)
	end)

	helpers.it("rearms a request that was waiting for its model", function()
		World.run(function(controller, world)
			world.core.get_current_model = function() return "" end
			controller.schedule_warmup_with_retry("api switch")
			controller.pause_warmup()
			world.core.get_current_model = function() return "remote/model" end
			controller.resume_warmup()
			helpers.assert_eq(world.delays, { 0.5 })
		end)
	end)

	helpers.it("reports the pause unsettled while its timer refuses to stop", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("test")
			world.cancel_answer = function() return false end
			helpers.assert_eq(controller.pause_warmup(), false)
			helpers.assert_eq(controller.resume_warmup(), false)
			world.cancel_answer = nil
			helpers.assert_eq(controller.resume_warmup(), true, "a refused resume must keep its intent")
			helpers.assert_eq(world.delays, { 0.5, 0.5 })
		end)
	end)
end)

helpers.describe("warmup paused from inside its own work", function()
	helpers.it("rearms a chain paused from inside its own attempt", function()
		World.run(function(controller, world)
			controller.schedule_warmup_with_retry("test")
			-- An earlier attempt must not wear the in-flight fence out.
			world.fire()
			world.core.is_backend_ready = function()
				world.paused = controller.pause_warmup()
				return false
			end
			world.fire()
			helpers.assert_eq(world.paused, false, "the attempt is still on the stack")
			helpers.assert_eq(#world.warmed, 1)
			helpers.assert_eq(controller.resume_warmup(), true)
			helpers.assert_eq(world.delays, { 0.5, 4, 0.5 })
		end)
	end)

	helpers.it("rearms a chain paused while its timer was being acquired", function()
		World.run(function(controller, world)
			world.after = function(handle)
				world.paused = controller.pause_warmup()
				return handle, true
			end
			helpers.assert_eq(controller.schedule_warmup_with_retry("test"), false)
			helpers.assert_eq(world.paused, false, "the acquisition is still on the stack")
			helpers.assert_eq(world.handles[1].timer, nil, "the superseded timer must be rolled back")
			helpers.assert_eq(controller.pause_warmup(), true)
			helpers.assert_eq(controller.resume_warmup(), true)
			helpers.assert_eq(world.delays, { 0.5, 0.5 })
		end)
	end)

	helpers.it("warms a model chosen during the pause only at resume", function()
		World.run(function(controller, world)
			helpers.assert_eq(controller.defer_to_resume("model switch"), true)
			helpers.assert_eq(world.delays, {})
			helpers.assert_eq(controller.resume_warmup(), true)
			helpers.assert_eq(world.delays, { 0.5 })
		end)
	end)
end)
