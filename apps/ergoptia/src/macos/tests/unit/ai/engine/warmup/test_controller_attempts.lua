--- tests/unit/ai/engine/warmup/test_controller_attempts.lua

--- ==============================================================================
--- MODULE: Warmup Controller Attempts
--- DESCRIPTION:
--- What one attempt asks of the AI core, when it arms the next one and with which
--- delay. A warmup that keeps polling a ready or failed backend wastes the GPU; one
--- that stops on a passing hiccup leaves the first prediction slow.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.warmup_world_fixture")

local EVERY_QUESTION = { "is_backend_ready", "is_backend_load_failed", "get_current_model", "get_backend",
	"get_active_profile", "warmup_model" }

--- Schedules one chain and forgets the question its scheduling asked.
local function scheduled(callback)
	World.run(function(controller, world)
		helpers.assert_eq(controller.schedule_warmup_with_retry("test"), true)
		world.asked = {}
		callback(controller, world)
	end)
end

helpers.describe("warmup attempts: retry delays", function()
	helpers.it("doubles the delay after each attempt up to the cap", function()
		scheduled(function(_, world)
			for _ = 1, 5 do world.fire() end
			helpers.assert_eq(world.delays, { 0.5, 4, 8, 10, 10, 10 })
			helpers.assert_eq(#world.warmed, 5)
			helpers.assert_eq(World.errors(world), 0)
		end)
	end)

	helpers.it("sends the live model and profile, asking for each in order", function()
		scheduled(function(_, world)
			world.core.get_current_model = function() return "org/other" end
			world.fire()
			helpers.assert_eq(world.warmed, { { n = 2, "org/other", "profile" } })
			helpers.assert_eq(world.asked, EVERY_QUESTION)
		end)
	end)

	helpers.it("keeps the delay while the request itself is still held back", function()
		scheduled(function(_, world)
			world.core.warmup_model = function() return true, false end
			world.fire()
			world.fire()
			world.core.warmup_model = function() end
			world.fire()
			helpers.assert_eq(world.delays, { 0.5, 2, 2, 4 })
		end)
	end)

	helpers.it("backs off after every other answer of the request", function()
		for label, answer in pairs({
			["accepted"] = function() return true, true end,
			["accepted without an observation"] = function() return true end,
			["refused"] = function() return false, false end,
			["no result"] = function() return nil, false end,
			["thrown true"] = function() error(true, 0) end,
		}) do
			scheduled(function(_, world)
				world.core.warmup_model = answer
				world.fire()
				helpers.assert_eq(world.delays, { 0.5, 4 }, label)
			end)
		end
	end)

	helpers.it("logs a request that raised and tries again", function()
		scheduled(function(_, world)
			world.core.warmup_model = function() error("no server") end
			world.fire()
			helpers.assert_eq(World.errors(world), 1)
			helpers.assert_eq(world.delays, { 0.5, 4 })
		end)
	end)

	helpers.it("keeps the chain alive without a request while no model is resolved", function()
		for _, model in ipairs({ "", false, 7 }) do
			scheduled(function(_, world)
				world.core.get_current_model = function() return model end
				world.fire()
				helpers.assert_eq(world.delays, { 0.5, 4 })
				helpers.assert_eq(world.warmed, {})
				world.core.get_current_model = function() return "org/model" end
				world.fire()
				helpers.assert_eq(world.delays, { 0.5, 4, 8 })
				helpers.assert_eq(#world.warmed, 1)
			end)
		end
	end)

	helpers.it("sends the request even when the backend name cannot be read", function()
		scheduled(function(_, world)
			world.core.get_backend = function() error("no backend") end
			world.fire()
			helpers.assert_eq(#world.warmed, 1)
			helpers.assert_eq(world.delays, { 0.5, 4 })
		end)
	end)
end)

helpers.describe("warmup attempts: end of the chain", function()
	--- Fires one attempt and asserts that it ended the chain after the given questions.
	local function assert_ends(world, questions, errors)
		world.fire()
		helpers.assert_eq(world.asked, questions)
		helpers.assert_eq(world.delays, { 0.5 })
		helpers.assert_eq(World.errors(world), errors)
	end

	helpers.it("stops when the AI is disabled or its state cannot be read", function()
		scheduled(function(_, world) world.enabled = false; assert_ends(world, {}, 0) end)
		scheduled(function(_, world) world.enabled = 1; assert_ends(world, {}, 0) end)
		scheduled(function(_, world)
			world.enabled = function() error("no state") end
			assert_ends(world, {}, 1)
		end)
	end)

	helpers.it("stops when the backend is ready or its load failed", function()
		scheduled(function(_, world)
			world.core.is_backend_ready = function() return true end
			assert_ends(world, { "is_backend_ready" }, 0)
		end)
		scheduled(function(_, world)
			world.core.is_backend_load_failed = function() return true end
			assert_ends(world, { "is_backend_ready", "is_backend_load_failed" }, 0)
		end)
	end)

	helpers.it("stops when the model or the profile cannot be resolved", function()
		scheduled(function(_, world)
			world.core.get_current_model = function() error("no model") end
			assert_ends(world, { "is_backend_ready", "is_backend_load_failed", "get_current_model" }, 1)
		end)
		scheduled(function(_, world)
			world.core.get_active_profile = function() error("no profile") end
			assert_ends(world, { "is_backend_ready", "is_backend_load_failed", "get_current_model",
				"get_backend", "get_active_profile" }, 1)
		end)
	end)

	helpers.it("warms a backend that reports neither readiness nor load failure", function()
		World.run(function(controller, world)
			world.ports.core_llm.is_backend_ready = nil
			world.ports.core_llm.is_backend_load_failed = nil
			controller.schedule_warmup_with_retry("test")
			world.fire()
			helpers.assert_eq(#world.warmed, 1)
		end)
	end)
end)

helpers.describe("warmup attempts: dependencies that raise or stop the chain", function()
	helpers.it("contains a raising readiness probe and leaves the controller usable", function()
		scheduled(function(controller, world)
			world.core.is_backend_ready = function() error("probe broke") end
			world.fire()
			helpers.assert_eq(World.errors(world), 1)
			helpers.assert_eq(world.warmed, {})
			helpers.assert_eq(controller.stop(), true, "the raised callback must not stay in flight")
			world.core.is_backend_ready = function() return false end
			helpers.assert_eq(controller.schedule_warmup_with_retry("again"), true)
		end)
	end)

	helpers.it("asks nothing more once a dependency stopped the chain", function()
		for index, name in ipairs(EVERY_QUESTION) do
			scheduled(function(controller, world)
				local answer = world.core[name]
				world.core[name] = function() controller.stop(); return answer() end
				world.fire()
				helpers.assert_eq(world.asked, table.move(EVERY_QUESTION, 1, index, 1, {}), name)
				helpers.assert_eq(world.delays, { 0.5 }, name)
			end)
		end
	end)

	helpers.it("does not even read the enabled gate once the timer's stop ended the chain", function()
		scheduled(function(controller, world)
			local reads = 0
			world.enabled = function() reads = reads + 1; return true end
			world.on_cancel = function() controller.stop() end
			world.fire()
			helpers.assert_eq(reads, 0)
			helpers.assert_eq(world.asked, {})
		end)
	end)

	helpers.it("asks nothing once the enabled gate stopped the chain", function()
		scheduled(function(controller, world)
			world.enabled = function() controller.stop(); return true end
			world.fire()
			helpers.assert_eq(world.asked, {})
			helpers.assert_eq(world.delays, { 0.5 })
		end)
	end)

	helpers.it("reports no failure of a dependency that raised after stopping the chain", function()
		for _, name in ipairs({ "get_current_model", "get_active_profile", "warmup_model" }) do
			scheduled(function(controller, world)
				world.core[name] = function()
					controller.stop()
					world.before = World.errors(world)
					error("late")
				end
				world.fire()
				helpers.assert_eq(World.errors(world), world.before, name)
				helpers.assert_eq(world.delays, { 0.5 }, name)
			end)
		end
	end)
end)
