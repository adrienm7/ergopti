--- tests/unit/ai/engine/warmup/test_controller_log_identity.lua

--- ==============================================================================
--- MODULE: Warmup Controller Log Identity
--- DESCRIPTION:
--- A slow first prediction is diagnosed from the log alone. Each refusal must name
--- the operation that refused, under the controller's tag.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")
local World = require("tests.support.ai.warmup_world_fixture")

--- Runs a scenario and asserts how its error lines start.
local function assert_errors(expected, scenario, options)
	World.run(function(controller, world, records)
		scenario(controller, world)
		local errors = Fixture.texts(records, "error")
		helpers.assert_eq(#errors, #expected, table.concat(errors, "\n"))
		for index, prefix in ipairs(expected) do
			helpers.assert_eq(errors[index]:sub(1, #prefix), prefix)
		end
		for _, record in ipairs(records) do helpers.assert_eq(record.tag, "llm.warmup_controller") end
	end, options)
end

local function refuse() return false end
local function raise() error("broken") end

--- Asserts that one debug line holds a text.
local function assert_debug(records, expected)
	for _, text in ipairs(Fixture.texts(records, "debug")) do
		if text:find(expected, 1, true) then return end
	end
	error("no debug line holds: " .. expected)
end

helpers.describe("warmup controller log identity", function()
	helpers.it("names the call that came before the initialization", function()
		assert_errors({
			"'schedule_warmup_with_retry' called before M.init() — dependencies not initialized",
			"'defer_to_resume' called before M.init() — dependencies not initialized",
		}, function(controller)
			controller.schedule_warmup_with_retry("early")
			controller.defer_to_resume("early")
		end, { uninitialized = true })
	end)

	helpers.it("logs one start and one success for the initialization", function()
		World.run(function(controller, world, records)
			helpers.assert_eq(#Fixture.texts(records, "start"), 1)
			helpers.assert_eq(#Fixture.texts(records, "success"), 1)
			controller.init(world.ports)
			helpers.assert_eq(#Fixture.texts(records, "success"), 1, "a duplicate call initializes nothing")
			helpers.assert_eq(#Fixture.texts(records, "warn"), 1)
			controller.init({ core_llm = {}, get_llm_enabled = refuse })
			helpers.assert_eq(#Fixture.texts(records, "error"), 1)
		end)
	end)
end)

helpers.describe("warmup controller refused operation names", function()
	helpers.it("names the operation whose timer refused to stop", function()
		assert_errors({
			"M.stop: warmup timer cleanup remains pending",
			"schedule_warmup_with_retry: warmup timer cleanup remains pending",
			"disabled warmup schedule: warmup timer cleanup remains pending",
		}, function(controller, world)
			controller.schedule_warmup_with_retry("test")
			world.cancel_answer = refuse
			controller.stop()
			controller.schedule_warmup_with_retry("test")
			world.enabled = false
			controller.schedule_warmup_with_retry("test")
		end)
		assert_errors({ "warmup timer completion: warmup timer cleanup remains pending" }, function(controller, world)
			controller.schedule_warmup_with_retry("test")
			world.cancel_answer = refuse
			world.fire()
		end)
		assert_errors({
			"warmup timer acquisition rollback: warmup timer cleanup remains pending", "Warmup timer acquisition failed",
		}, function(controller, world)
			world.after = function(handle) return handle, false end
			world.cancel_answer = refuse
			controller.schedule_warmup_with_retry("test")
		end)
	end)

	helpers.it("names the operation that a call in flight refused", function()
		assert_errors({ "M.stop: warmup ownership boundary is still in flight" }, function(controller, world)
			controller.schedule_warmup_with_retry("test")
			world.core.is_backend_ready = function() controller.stop() return false end
			world.fire()
		end)
	end)
end)

helpers.describe("warmup controller raised dependency names", function()
	helpers.it("names the step whose dependency raised", function()
		assert_errors({ "schedule_warmup_with_retry: live LLM gate read failed" }, function(controller, world)
			world.enabled = raise
			controller.schedule_warmup_with_retry("test")
		end)
		assert_errors({ "menu switch: backend model resolution failed" }, function(controller, world)
			world.core.get_current_model = raise
			controller.schedule_warmup_with_retry("menu switch")
		end)
		assert_errors({ "warmup retry: live LLM gate read failed" }, function(controller, world)
			controller.schedule_warmup_with_retry("test")
			world.enabled = raise
			world.fire()
		end)
		assert_errors({ "Warmup timer delivery failed" }, function(controller, world)
			controller.schedule_warmup_with_retry("test")
			world.core.is_backend_ready = raise
			world.fire()
		end)
		assert_errors({ "warmup timer completion", "Warmup timer settlement continuation failed" }, function(controller, world)
			controller.schedule_warmup_with_retry("test")
			world.cancel_answer = refuse
			world.fire()
			world.core.is_backend_ready = raise
			world.settle(world.handles[1])
		end)
	end)
end)

helpers.describe("warmup controller request names", function()
	helpers.it("names the backend of an attempt, or says that it is unknown", function()
		for name, answer in pairs({ ["(backend: mlx,"] = function() return "mlx" end, ["(backend: unknown,"] = raise }) do
			World.run(function(controller, world, records)
				world.core.get_backend = answer
				controller.schedule_warmup_with_retry("test")
				world.fire()
				assert_debug(records, name)
			end)
		end
	end)

	helpers.it("names who asked for a warmup that was deferred or resumed", function()
		World.run(function(controller, world, records)
			controller.defer_to_resume("model switch")
			world.core.get_current_model = function() return "" end
			controller.resume_warmup()
			assert_debug(records, "model switch: warmup deferred")
			assert_debug(records, "script-control resume: warmup skipped")
		end)
	end)
end)

helpers.describe("warmup controller end of chain reasons", function()
	helpers.it("says why an attempt ended or postponed its chain", function()
		for reason, script in pairs({
			["LLM disabled"] = function(world) world.enabled = false end,
			["Backend ready"] = function(world) world.core.is_backend_ready = function() return true end end,
			["Backend load failed"] = function(world) world.core.is_backend_load_failed = function() return true end end,
			["Model not resolved yet — retrying in 4s"] = function(world) world.core.get_current_model = function() return "" end end,
		}) do
			World.run(function(controller, world, records)
				controller.schedule_warmup_with_retry("test")
				script(world)
				world.fire()
				assert_debug(records, reason)
			end)
		end
	end)

	helpers.it("does not call an unreadable gate a disabled AI", function()
		World.run(function(controller, world, records)
			controller.schedule_warmup_with_retry("test")
			world.enabled = raise
			world.fire()
			helpers.assert_true(#Fixture.texts(records, "debug") > 0)
			for _, text in ipairs(Fixture.texts(records, "debug")) do
				helpers.assert_nil(text:find("LLM disabled", 1, true), text)
			end
		end)
	end)

	helpers.it("traces who scheduled, skipped, stopped and replayed a warmup", function()
		World.run(function(controller, world, records)
			controller.schedule_warmup_with_retry("menu switch")
			assert_debug(records, "Scheduling warmup for 'org/model' in 0s (from menu switch,")
			controller.stop()
			assert_debug(records, "Warmup retry chain cancelled")
			world.core.get_current_model = function() return "" end
			controller.schedule_warmup_with_retry("api switch")
			controller.retry_deferred_warmup("restore")
			assert_debug(records, "Replaying warmup deferred by 'api switch' after restore")
			world.enabled = false
			controller.schedule_warmup_with_retry("toggle")
			assert_debug(records, "toggle: warmup skipped — live LLM gate is disabled")
		end)
	end)
end)
