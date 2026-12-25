--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_managed_runtime.lua

--- ==============================================================================
--- MODULE: Engine Runtime, The Managed Owner
--- DESCRIPTION:
--- Response receipts, stops, shutdowns and the ports the managed Ollama drives
--- the engine with.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine, BACKEND = World.with_engine, World.BACKEND
local CLOSINGS, settled_owner = Core.CLOSINGS, Core.settled_owner

helpers.describe("engine runtime: response receipts", function()
	helpers.it("without a managed runtime, a receipt lasts until the app's runtime stops", function()
		with_engine(nil, function(world)
			local receipt = world.engine.capture_runtime_response()
			helpers.assert_eq(type(receipt), "table")
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), true)
			helpers.assert_eq(world.engine.runtime_response_current({}, "http://ollama"), false, "a forged receipt")
			world.engine.stop_runtime()
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), false)
			receipt = world.engine.capture_runtime_response()
			world.engine.acquire_configuration(settled_owner())
			helpers.assert_nil(world.engine.capture_runtime_response())
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), false)
		end)
		with_engine(nil, function(world)
			local receipt = world.engine.capture_runtime_response()
			world.engine.shutdown_runtime()
			helpers.assert_nil(world.engine.capture_runtime_response())
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), false)
		end)
	end)

	helpers.it("a managed runtime answers for its own capture", function()
		with_engine({ enabled = false }, function(world)
			local before = world.engine.capture_runtime_response()
			world.build_owner()
			helpers.assert_eq(world.engine.runtime_response_current(before, "o"), false, "made before the owner")
			local app = {}
			world.on_capture = function() return app end
			local receipt = world.engine.capture_runtime_response()
			helpers.assert_eq(world.capture_self, world.controller)
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "origin"), true)
			helpers.assert_eq(world.response.self, world.controller)
			helpers.assert_eq(world.response.app, app)
			helpers.assert_eq(world.response.origin, "origin")
			for _, answer in ipairs({ false, "yes" }) do
				world.response_ok = answer
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "origin"), false)
			end
			world.on_response = function() error("closed") end
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "origin"), false)
		end)
	end)

	helpers.it("a capture that fails, is malformed or loses its owner gives no receipt", function()
		for index, capture in ipairs({
			function() error("closed") end, function() return nil end, function() return "app" end,
		}) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				world.on_capture = capture
				helpers.assert_nil(world.engine.capture_runtime_response(), "case " .. index)
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				close(world)
				local captures = world.captures
				helpers.assert_nil(world.engine.capture_runtime_response(), "closing " .. index)
				helpers.assert_eq(world.captures, captures, "a closed engine asks its controller nothing")
			end)
		end
		for index, lose in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.stop_runtime() end,
			function(world) world.engine.init(world.options) end }) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				world.on_capture = function() lose(world); return {} end
				helpers.assert_nil(world.engine.capture_runtime_response(), "loss " .. index)
			end)
		end
	end)
end)

helpers.describe("engine runtime: response receipts, part 2", function()
	helpers.it("a controller whose methods or identity changed is not trusted", function()
		local changes = {
			function(world) world.controller.capture_response = function() return {} end end,
			function(world) world.controller.response_current = function() return true end end,
			function(world) world.owner.controller = setmetatable({}, { __index = world.controller }) end,
		}
		for index, change in ipairs(changes) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				local receipt = world.engine.capture_runtime_response()
				change(world)
				world.response = nil
				helpers.assert_nil(world.engine.capture_runtime_response(), "case " .. index)
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "o"), false, "case " .. index)
				helpers.assert_nil(world.response, "it is not even asked")
			end)
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				local receipt = world.engine.capture_runtime_response()
				world.on_response = function() change(world); return true end
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "o"), false, "during, case " .. index)
			end)
		end
		for index, lose in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.stop_runtime() end }) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				local receipt = world.engine.capture_runtime_response()
				world.on_response = function() lose(world); return true end
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "o"), false, "loss " .. index)
			end)
		end
		for _, method in ipairs({ "capture_response", "response_current" }) do
			with_engine({ enabled = false }, function(world)
				world.controller[method] = nil
				world.build_owner()
				helpers.assert_nil(world.engine.capture_runtime_response(), method)
			end)
		end
	end)
end)

helpers.describe("engine runtime: stopping and shutting down", function()
	helpers.it("a stop is acknowledged only when every owner has stopped", function()
		with_engine({ enabled = false }, function(world)
			helpers.assert_eq(world.engine.stop_runtime(), true, "nothing is running")
			world.build_owner()
			helpers.assert_eq(world.engine.stop_runtime(), true)
			helpers.assert_eq(world.stops, 1)
			for name, value in pairs({ inventory_cancel = false, warmup_stop = false, stop_result = false, debt = true }) do
				local good = world[name]
				world[name] = value
				helpers.assert_eq(world.engine.stop_runtime(), false, name)
				world[name] = good
			end
			helpers.assert_eq(world.engine.stop_runtime(), true)
			world.on_stop = function() world.on_stop = nil; world.engine.init(world.options) end
			helpers.assert_eq(world.engine.stop_runtime(), false, "the owner was replaced meanwhile")
		end)
	end)

	helpers.it("a model inventory whose owner was replaced is never taken as stopped", function()
		local changes = {
			function() package.loaded["ai.engine.settings.profiles"] = {} end,
			function(world) world.profiles.cancel_model_inventory = function() return true end end,
		}
		for index, change in ipairs(changes) do
			with_engine(nil, function(world)
				helpers.assert_eq(world.engine.stop_runtime(), true)
				change(world)
				helpers.assert_eq(world.engine.stop_runtime(), false, "case " .. index)
			end)
		end
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.runtime_pending(), false)
			world.inventory_pending = true
			helpers.assert_eq(world.engine.runtime_pending(), true)
			world.inventory_pending = nil
			helpers.assert_eq(world.engine.runtime_pending(), true, "an unknown state is pending")
			world.inventory_pending = false
			world.profiles.model_inventory_pending = function() return false end
			helpers.assert_eq(world.engine.runtime_pending(), true)
		end)
		with_engine(nil, function(world)
			package.loaded["ai.engine.settings.profiles"] = {}
			helpers.assert_eq(world.engine.runtime_pending(), true)
		end)
	end)

	helpers.it("profiles without an inventory cannot acknowledge a stop", function()
		with_engine(nil, function(world)
			world.profiles.cancel_model_inventory, world.profiles.model_inventory_pending = nil, nil
			world.engine.init(world.options)
			helpers.assert_eq(world.engine.stop_runtime(), false)
			helpers.assert_eq(world.engine.runtime_pending(), true)
		end)
	end)

	helpers.it("the owner's cleanup debt stays pending", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			helpers.assert_eq(world.engine.runtime_pending(), false)
			world.debt, world.dispatched = true, true
			helpers.assert_eq(world.engine.runtime_pending(), true)
			helpers.assert_eq(world.engine.enable(), false, "and nothing is enabled over it")
		end)
	end)
end)

helpers.describe("engine runtime: stopping and shutting down, part 2", function()
	helpers.it("a shutdown stops everything and acknowledges only a complete stop", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			local revision = world.engine.streaming_revision()
			world.admission_cancels = 0
			helpers.assert_eq(world.engine.shutdown_runtime(), true)
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(world.shutdowns, 1)
			helpers.assert_eq(world.delete_cancels, 1)
			helpers.assert_eq(world.admission_cancels, 1)
			helpers.assert_eq(world.selection_cancels, 1)
			helpers.assert_eq(world.engine.init(world.options), false, "a closed engine never restarts")
		end)
		for name, value in pairs({ admission_cancel = false, transfers = false, delete_cancel = false, stop_result = false,
			selection_cancel = false }) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				world[name] = value
				helpers.assert_eq(world.engine.shutdown_runtime(), false, name)
				world[name] = true
				helpers.assert_eq(world.engine.shutdown_runtime(), true, name .. " retried")
			end)
		end
		with_engine(nil, function(world)
			world.on_selection_cancel = function() error("gone") end
			helpers.assert_eq(world.engine.shutdown_runtime(), false)
		end)
		with_engine({ init = { cancel_selection = false } }, function(world)
			helpers.assert_eq(world.engine.shutdown_runtime(), true, "no selection reader, no admission")
		end)
	end)

	helpers.it("a shutdown cancels the timers, and one that cannot be cancelled is not acknowledged", function()
		with_engine({ prefs = { ["llm.trigger.debounce_ms"] = 500 } }, function(world)
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			helpers.assert_eq(world.engine.shutdown_runtime(), true)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
		end)
		with_engine({ prefs = { ["llm.trigger.debounce_ms"] = 500 } }, function(world)
			world.scheduler.cancel = function() return false end
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.engine.shutdown_runtime(), false)
			helpers.assert_eq(world.engine.runtime_pending(), true)
		end)
		with_engine({ prefs = { ["llm.trigger.min_request_interval_ms"] = 5000 } }, function(world)
			world.engine.predict("Bonjour ")
			local sent = #world.chats
			world.engine.dismiss()
			world.engine.predict("Bonjour ")
			helpers.assert_eq(world.scheduler.activeCount(), 1, "a request waiting its interval")
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			world.scheduler.test.advance(10)
			helpers.assert_eq(#world.chats, sent)
		end)
	end)

	helpers.it("a pause stops the runtime, a resume warms the model again", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			helpers.assert_eq(world.engine.on_pause_change(true), true)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_eq(world.engine.on_pause_change(false), true)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(world.warmups[1], "resume")
		end)
	end)
end)

helpers.describe("engine runtime: the ports the managed runtime drives the engine with", function()
	helpers.it("reports the engine's live state", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			helpers.assert_eq(world.owner_profiles, world.profiles)
			helpers.assert_eq(world.ports.backend_key, BACKEND)
			local state = world.ports.state()
			helpers.assert_eq(state.backend, "ollama")
			helpers.assert_eq(state.model, "m1")
			helpers.assert_eq(state.origin, "http://ollama")
			helpers.assert_eq(state.revision, world.engine.streaming_revision())
			helpers.assert_eq(state.enabled, false)
			helpers.assert_eq(state.paused, false)
			helpers.assert_eq(state.blocked, false)
			world.paused = true
			helpers.assert_eq(world.ports.state().paused, true)
			world.engine.stop_runtime()
			helpers.assert_eq(world.ports.state().app_epoch, state.app_epoch + 1)
			local owner = settled_owner()
			world.engine.acquire_configuration(owner)
			helpers.assert_eq(world.ports.state().blocked, true)
			helpers.assert_eq(world.ports.state().app_epoch, state.app_epoch + 2)
			world.engine.release_configuration(owner)
			helpers.assert_eq(world.ports.state().blocked, false)
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.ports.state().blocked, true)
		end)
	end)

	helpers.it("a write, an enable and its compensation need the originating revision and app", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			local ports = world.ports
			local function now() local state = ports.state(); return state.revision, state.app_epoch end
			local function observed() return true end
			local revision, epoch = now()
			helpers.assert_eq(ports.admit_write(revision, epoch, false, observed), true)
			helpers.assert_eq(ports.admit_write(revision + 1, epoch, false, observed), false)
			helpers.assert_eq(ports.admit_write(revision, epoch + 1, false, observed), false)
			helpers.assert_eq(ports.admit_write(revision, epoch, true, observed), false)
			helpers.assert_eq(ports.admit_write(revision, epoch, false, nil), false)
			helpers.assert_eq(ports.admit_write(revision, epoch, false, function() return "yes" end), false)
			helpers.assert_eq(ports.publish_enabled(revision + 1, epoch), false)
			helpers.assert_eq(ports.publish_enabled(revision, epoch + 1), false)
			world.paused = true
			helpers.assert_eq(ports.admit_write(revision, epoch, false, observed), false)
			helpers.assert_eq(ports.publish_enabled(revision, epoch), false)
			world.paused = false
			helpers.assert_eq(world.engine.is_enabled(), false)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_eq(ports.publish_enabled(revision, epoch), true)
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(world.warmups[1], "local runtime")
			helpers.assert_eq(ports.publish_enabled(revision, epoch), false, "published once")
			helpers.assert_eq(ports.restore_disabled(revision + 1, epoch), false)
			helpers.assert_eq(ports.restore_disabled(revision, epoch + 1), false)
			world.paused = true
			helpers.assert_eq(ports.restore_disabled(revision, epoch), false)
			world.paused = false
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(ports.restore_disabled(revision, epoch), true)
			helpers.assert_eq(world.engine.is_enabled(), false)
		end)
	end)
end)

helpers.describe("engine runtime: the ports the managed runtime drives the engine with, part 2", function()
	helpers.it("a compensated enable makes the inventory of the tooltip's keys stale", function()
		local function frame()
			return { validation = {}, navigation = {}, enabled = true, current = function() return true end,
				sealed = function() return true end }
		end
		with_engine({ enabled = false, collision_frame = frame }, function(world)
			world.build_owner()
			local state = world.ports.state()
			helpers.assert_eq(world.ports.publish_enabled(state.revision, state.app_epoch), true)
			local inventory = world.engine.capture_collision_inventory()
			helpers.assert_eq(inventory.sealed(), true)
			helpers.assert_eq(world.ports.restore_disabled(state.revision, state.app_epoch), true)
			helpers.assert_eq(inventory.sealed(), false)
		end)
	end)

	helpers.it("a closed engine admits none of them, even at its live revision", function()
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				close(world)
				local state = world.ports.state()
				helpers.assert_eq(world.ports.admit_write(state.revision, state.app_epoch, false, function() return true end),
					false, "case " .. index)
				helpers.assert_eq(world.ports.publish_enabled(state.revision, state.app_epoch), false)
				helpers.assert_eq(world.ports.restore_disabled(state.revision, state.app_epoch), false)
				helpers.assert_eq(world.engine.is_enabled(), false)
			end)
		end
	end)
end)
