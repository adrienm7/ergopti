--- tests/unit/ai/engine/backends/test_core_network_bootstrap_timer.lua

--- ==============================================================================
--- MODULE: LLM core, the timer of the network bootstrap
--- DESCRIPTION:
--- The first backend probes leave from one owned timer. Whatever happens to its
--- arming (refused, raised, delivered too early, replaced while it is stopped),
--- the probes run at most once and a refusal leaves the bootstrap retryable.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_core = require("tests.support.ai.engine_core_ports_fixture").with_core

--- Runs a case with every HTTP probe recorded in world.probes.
local function with_probes(body)
	with_core({}, function(core, world)
		world.probes = {}
		world.hs.timer.secondsSinceEpoch = function() return 1000 end
		world.hs.http.asyncGet = function(url) world.probes[#world.probes + 1] = url end
		body(core, world)
	end)
end

helpers.describe("the network bootstrap of the AI", function()
	helpers.it("detects the backend and opens the connections once, on the next turn", function()
		with_probes(function(core, world)
			helpers.assert_eq(core.start_background_network_bootstrap(), true)
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(world.timers[2].delay, 0)
			helpers.assert_eq(world.logged("debug", "Background LLM network bootstrap scheduled."), 1)
			helpers.assert_eq(core.start_background_network_bootstrap(), true)
			helpers.assert_eq(world.logged("debug", "already scheduled — skipping duplicate call"), 1)
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(#world.probes, 0)

			helpers.assert_true(world.timers[2].fire())
			helpers.assert_eq(world.probes, {
				"http://ollama.fixture/api/version", "http://mlx.fixture/v1/models",
				"http://ollama.fixture/api/version", "http://mlx.fixture/v1/models",
			})
			world.timers[2].fn()
			helpers.assert_eq(core.start_background_network_bootstrap(), true)
			helpers.assert_eq(world.logged("debug", "already started — skipping duplicate call"), 1)
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(#world.probes, 4)
			helpers.assert_eq(#world.cancels, 0)
		end)
	end)

	helpers.it("still opens the connections when the detection raises, and records it", function()
		with_probes(function(core, world)
			core.auto_detect_backend = function() error("detection exploded") end
			helpers.assert_true(core.start_background_network_bootstrap())
			helpers.assert_true(world.timers[2].fire())
			helpers.assert_eq(#world.probes, 2)
			helpers.assert_eq(world.logged("error", "detection exploded"), 1)
			helpers.assert_eq(core.configuration_idle(), true)
		end)
	end)

	helpers.it("treats a start from inside its own probes as already done", function()
		with_probes(function(core, world)
			local nested
			core.auto_detect_backend = function() nested = core.start_background_network_bootstrap() end
			helpers.assert_true(core.start_background_network_bootstrap())
			helpers.assert_true(world.timers[2].fire())
			helpers.assert_eq(nested, true)
			helpers.assert_eq(#world.timers, 2)
		end)
	end)

	helpers.it("refuses a start from inside its own arming", function()
		with_probes(function(core, world)
			local nested
			world.during_after = function() nested = core.start_background_network_bootstrap() end
			helpers.assert_eq(core.start_background_network_bootstrap(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(world.logged("error", "Background LLM bootstrap acquisition is still in flight."), 1)
			helpers.assert_eq(#world.timers, 2)
		end)
	end)
end)

helpers.describe("a refused arming of the network bootstrap", function()
	for _, case in ipairs({
		{ mode = "raise", detail = "native arming exploded", armed = 0, cancels = 0 },
		{ mode = "nothing", detail = "scheduling was refused: nil.", armed = 0, cancels = 0 },
		{ mode = "settled", detail = "scheduling was refused: table", armed = 1, cancels = 0 },
		{ mode = "debt", detail = "scheduling was refused: table", armed = 1, cancels = 1 },
		{ mode = "early", detail = "scheduling was refused: table", armed = 1, cancels = 1 },
	}) do
		helpers.it("probes nothing and can be tried again after an arming that ended in " .. case.mode, function()
			with_probes(function(core, world)
				world.after_mode = case.mode
				helpers.assert_eq(core.start_background_network_bootstrap(), false)
				helpers.assert_eq(world.logged("error", case.detail), 1)
				helpers.assert_eq(world.logged("debug", "bootstrap scheduled"), 0)
				helpers.assert_eq(#world.cancels, case.cancels, "only a live timer is stopped")
				helpers.assert_eq(core.configuration_idle(), true)
				helpers.assert_eq(#world.timers, 1 + case.armed)
				if case.armed == 1 then world.timers[2].fn() end
				helpers.assert_eq(#world.probes, 0)

				helpers.assert_eq(core.start_background_network_bootstrap(), true)
				helpers.assert_eq(#world.cancels, case.cancels)
				helpers.assert_true(world.timers[2 + case.armed].fire())
				helpers.assert_eq(#world.probes, 4)
			end)
		end)
	end
end)

helpers.describe("a bootstrap timer that was refused but is still live", function()
	helpers.it("arms no sibling while its refused timer cannot be stopped", function()
		with_probes(function(core, world)
			world.after_mode, world.cancel_refusals = "debt", 2
			helpers.assert_eq(core.start_background_network_bootstrap(), false)
			helpers.assert_eq(core.configuration_idle(), false)
			helpers.assert_eq(core.start_background_network_bootstrap(), false)
			helpers.assert_eq(world.logged("error", "Background LLM bootstrap cleanup remains pending."), 1)
			helpers.assert_eq(#world.timers, 2)
			world.timers[2].fn()
			helpers.assert_eq(#world.probes, 0)
			helpers.assert_eq(core.start_background_network_bootstrap(), true)
			helpers.assert_eq(#world.timers, 3)
			world.timers[2].fn()
			helpers.assert_eq(#world.probes, 0, "the replaced timer stays inert")
		end)
	end)

	helpers.it("retries the stop of a timer that was delivered too early", function()
		with_probes(function(core, world)
			world.after_mode, world.cancel_refusals = "early", 1
			helpers.assert_eq(core.start_background_network_bootstrap(), false)
			helpers.assert_eq(core.start_background_network_bootstrap(), true)
			helpers.assert_eq(#world.cancels, 2)
			helpers.assert_true(world.timers[3].fire())
			helpers.assert_eq(#world.probes, 4)
		end)
	end)

	helpers.it("yields to a bootstrap armed while its refused timer was being stopped", function()
		with_probes(function(core, world)
			world.after_mode, world.cancel_refusals = "debt", 1
			helpers.assert_eq(core.start_background_network_bootstrap(), false)
			local nested
			world.during_cancel = function(handle)
				handle.timer = nil
				nested = core.start_background_network_bootstrap()
			end
			helpers.assert_eq(core.start_background_network_bootstrap(), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(world.logged("error",
				"Background LLM bootstrap cleanup was superseded during native settlement."), 1)
			helpers.assert_eq(#world.timers, 3)
			helpers.assert_true(world.timers[3].fire())
			helpers.assert_eq(#world.probes, 4)
		end)
	end)

	helpers.it("is done when a nested bootstrap already ran while its refused timer was being stopped", function()
		with_probes(function(core, world)
			world.after_mode, world.cancel_refusals = "debt", 1
			helpers.assert_eq(core.start_background_network_bootstrap(), false)
			world.during_cancel = function(handle)
				handle.timer = nil
				helpers.assert_true(core.start_background_network_bootstrap())
				helpers.assert_true(world.timers[3].fire())
			end
			helpers.assert_eq(core.start_background_network_bootstrap(), true)
			helpers.assert_eq(#world.timers, 3, "no second round of probes is armed")
			helpers.assert_eq(#world.probes, 4)
		end)
	end)
end)
