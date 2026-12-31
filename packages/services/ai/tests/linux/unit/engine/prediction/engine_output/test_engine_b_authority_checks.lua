--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_authority_checks.lua

--- ==============================================================================
--- MODULE: Engine Runtime, What A Lost Authority Stops
--- DESCRIPTION:
--- An admission, a receipt or a model transfer whose authority ended is refused
--- before anything more is asked of the daemon, the managed runtime or the
--- saved settings, and a second shutdown stops nothing twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine, BACKEND = World.with_engine, World.BACKEND

-- The managed runtime is only built from a refused switch-on
local OFF = { enabled = false }
local ENDINGS = { ["settings transaction"] = Core.CLOSINGS[1], shutdown = Core.CLOSINGS[2] }
local RESTARTS = { ["settings transaction"] = Core.CLOSINGS[1], shutdown = Core.CLOSINGS[2],
	["runtime stop"] = function(world) world.engine.stop_runtime() end }

helpers.describe("engine runtime: what a lost authority stops", function()
	for name, finish in pairs(ENDINGS) do
		helpers.it("asks the daemon nothing for a warmup after a " .. name, function()
			with_engine(nil, function(world)
				finish(world)
				local asked = 0
				world.on_pause_check = function() asked = asked + 1 end
				helpers.assert_nil(world.engine.warmup_target())
				helpers.assert_eq(asked, 0)
			end)
		end)

		helpers.it("stops no runtime for a backend whose admission brought a " .. name, function()
			with_engine(OFF, function(world)
				world.build_owner()
				local stops
				helpers.assert_eq(world.engine.set_backend("api", function()
					finish(world)
					stops = world.stops
					return true
				end), false)
				helpers.assert_eq(world.stops, stops)
			end)
		end)

		helpers.it("lists no model when a " .. name .. " comes as the finished download loads the profiles", function()
			with_engine(nil, function(world)
				local answers = {}
				world.engine.download_model("m2", "M2", function(...) answers[#answers + 1] = { ... } end)
				package.loaded["ai.engine.settings.profiles"] = nil
				package.preload["ai.engine.settings.profiles"] = function() finish(world); return world.profiles end
				local ok, err = pcall(world.downloads[1].on_done, true, "m2")
				package.preload["ai.engine.settings.profiles"] = nil
				if not ok then error(err, 0) end
				helpers.assert_eq({ world.refreshed, world.set, answers }, { 0, nil, {} })
			end)
		end)
	end

	for name, finish in pairs(RESTARTS) do
		helpers.it("gives no receipt when a " .. name .. " comes while it is captured", function()
			with_engine(OFF, function(world)
				world.build_owner()
				world.on_capture = function() world.on_capture = nil; finish(world); return { app = true } end
				helpers.assert_nil(world.engine.capture_runtime_response())
			end)
		end)

		helpers.it("does not ask the managed runtime about a receipt from before a " .. name, function()
			with_engine(OFF, function(world)
				world.build_owner()
				local receipt = world.engine.capture_runtime_response()
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), true)
				finish(world)
				world.response = nil
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), false)
				helpers.assert_nil(world.response)
			end)
		end)
	end
end)

helpers.describe("engine runtime: a backend change and a shutdown", function()
	helpers.it("offers the saved settings no backend once its last admission stopped the runtime", function()
		with_engine(nil, function(world)
			local writes, real = 0, world.preferences.set_many
			world.preferences.set_many = function(...) writes = writes + 1; return real(...) end
			helpers.assert_eq(world.engine.set_backend("api", function(phase)
				if phase == "after" then world.engine.stop_runtime() end
				return true
			end), false)
			helpers.assert_eq(writes, 0)
			helpers.assert_eq(world.preferences.get_many({ BACKEND })[BACKEND], "ollama")
		end)
	end)

	helpers.it("stops the timer of a held request once over two shutdowns", function()
		with_engine({ prefs = { ["llm.trigger.min_request_interval_ms"] = 5000,
			["llm.profiles.num_predictions"] = 1, ["llm.profiles.active"] = "raw" } }, function(world)
			local stops, real = 0, world.scheduler.cancel
			world.scheduler.cancel = function(handle) stops = stops + 1; return real(handle) end
			world.engine.predict("Bonjour ", { app_id = "editor" })
			world.chats[1].on_done("tout le monde")
			world.engine.dismiss()
			world.engine.predict("Bonjour ", { app_id = "editor" })
			helpers.assert_eq({ #world.chats, world.scheduler.activeCount() }, { 1, 1 })
			world.engine.shutdown_runtime()
			world.engine.shutdown_runtime()
			helpers.assert_eq({ stops, world.scheduler.activeCount() }, { 1, 0 })
		end)
	end)

	helpers.it("says that the AI was switched on", function()
		with_engine({ enabled = false }, function(world)
			world.on_enable = function(context) return context.commit(context.snapshot().source) end
			helpers.assert_eq(world.engine.enable(), true)
			helpers.assert_true(world.logged("info: Prediction engine enabled after current admission."))
		end)
	end)
end)
