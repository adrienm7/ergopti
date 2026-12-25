--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_backend.lua

--- ==============================================================================
--- MODULE: Engine Runtime, The Backend
--- DESCRIPTION:
--- Which backend is selected, who may change it, and where a prediction goes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine, BACKEND = World.with_engine, World.BACKEND
local CLOSINGS = Core.CLOSINGS

helpers.describe("engine runtime: the selected backend", function()
	helpers.it("reads the stored one, and the shipped one in place of an unknown value", function()
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_eq(#world.outdated, 0)
			local shipped = require("menu.engine.manifest_reader").default_for(BACKEND)
			world.preferences.get = function() return "retired" end
			helpers.assert_eq(world.engine.get_backend(), shipped)
			helpers.assert_eq(world.outdated[1].key, BACKEND)
			helpers.assert_eq(world.outdated[1].reason, "refused")
			helpers.assert_eq(world.outdated[1].logger, true)
			world.preferences.get = function() return nil end
			helpers.assert_eq(world.engine.get_backend(), shipped)
			helpers.assert_eq(#world.outdated, 1, "an absent value is not outdated")
			helpers.assert_eq(world.engine.is_backend("api"), true)
			helpers.assert_eq(world.engine.is_backend("ollama"), true)
			helpers.assert_eq(world.engine.is_backend("mlx"), false)
		end)
	end)

	helpers.it("a shipped default this build does not run is an error", function()
		with_engine(nil, function(world)
			local Manifest = require("menu.engine.manifest_reader")
			local original = Manifest.default_for
			world.preferences.get = function() return nil end
			Manifest.default_for = function() return "mlx" end
			local ok, err = pcall(world.engine.get_backend)
			Manifest.default_for = original
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), ": the manifest default prediction backend is not one this build runs")
		end)
	end)

	helpers.it("selecting one persists it, moves the revision and warms its model", function()
		with_engine(nil, function(world)
			local revision = world.engine.streaming_revision()
			world.engine.translate_selection("de")
			local before = #world.chats
			helpers.assert_eq(world.engine.set_backend("api"), true)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(world.warmups[1], "backend selected")
			helpers.assert_eq(world.cancels.ollama, before, "the request in flight is withdrawn")
			helpers.assert_eq(world.engine.set_backend("mlx"), false)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
		end)
	end)

	helpers.it("leaving Ollama stops the app's service, staying on it does not", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			helpers.assert_eq(world.engine.set_backend("ollama"), true)
			helpers.assert_eq(world.stops, 0)
			world.stop_result = false
			helpers.assert_eq(world.engine.set_backend("api"), false)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(world.engine.get_backend(), "ollama")
			world.stop_result = true
			world.admission_cancel = false
			helpers.assert_eq(world.engine.set_backend("api"), false, "a probe that cannot be retired")
			world.admission_cancel = true
			helpers.assert_eq(world.engine.set_backend("api"), true)
		end)
	end)
end)

helpers.describe("engine runtime: the selected backend, part 2", function()
	helpers.it("asks its caller before and after the revision moves", function()
		with_engine(nil, function(world)
			local phases = {}
			local revision = world.engine.streaming_revision()
			helpers.assert_eq(world.engine.set_backend("api", function(phase)
				phases[#phases + 1] = phase .. (world.engine.streaming_revision() - revision)
				return true
			end), true)
			helpers.assert_eq(table.concat(phases, "|"), "before0|after1")
			helpers.assert_eq(world.engine.set_backend("ollama", "x"), false)
			for _, refused in ipairs({ "before", "after" }) do
				helpers.assert_eq(world.engine.set_backend("ollama", function(phase) return phase ~= refused end), false)
				helpers.assert_eq(world.engine.set_backend("ollama", function(phase)
					if phase == refused then error("changed") end
					return true
				end), false)
				helpers.assert_eq(world.engine.set_backend("ollama", function(phase) return phase ~= refused or "yes" end), false)
			end
			helpers.assert_eq(world.engine.get_backend(), "api")
		end)
	end)

	helpers.it("a change during either question or the write refuses the selection", function()
		local interruptions = { CLOSINGS[1], CLOSINGS[2], function(world) world.engine.cancel() end,
			function(world) world.engine.stop_runtime() end }
		for index, interrupt in ipairs(interruptions) do
			for _, moment in ipairs({ "before", "after" }) do
				with_engine(nil, function(world)
					local revision
					local answer = world.engine.set_backend("api", function(phase)
						if phase == moment then interrupt(world); revision = world.engine.streaming_revision() end
						return true
					end)
					helpers.assert_eq(answer, false, moment .. index)
					helpers.assert_eq(world.engine.get_backend(), "ollama")
					helpers.assert_eq(world.engine.streaming_revision(), revision, "nothing follows the change")
					helpers.assert_eq(#world.warmups, 0)
				end)
			end
			with_engine(nil, function(world)
				local write = world.preferences.set_many
				world.preferences.set_many = function(values, source, current)
					world.admitted_before = current()
					interrupt(world)
					world.admitted_after = current()
					return write(values, source)
				end
				helpers.assert_eq(world.engine.set_backend("api"), false, "write " .. index)
				helpers.assert_eq(world.admitted_before, true)
				helpers.assert_eq(world.admitted_after, false, "write " .. index)
				helpers.assert_eq(#world.warmups, 0)
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				local asked = 0
				helpers.assert_eq(world.engine.set_backend("api", function() asked = asked + 1; return true end), false)
				helpers.assert_eq(asked, 0, "case " .. index)
				helpers.assert_eq(world.engine.can_configure_local_servers(), false)
			end)
		end
		with_engine(nil, function(world)
			world.preferences.set_many = function() return false end
			helpers.assert_eq(world.engine.set_backend("api"), false)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_eq(world.engine.can_configure_local_servers(), true)
		end)
	end)
end)

helpers.describe("engine runtime: where a prediction is sent", function()
	helpers.it("the API backend sends to the active entry and its model, or its provider's", function()
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			world.entry = { id = "e1", provider = "acme", model = "own" }
			local module, entry, model = world.engine.resolve_backend()
			helpers.assert_eq(module, world.remote)
			helpers.assert_eq(entry, world.entry)
			helpers.assert_eq(model, "own")
			helpers.assert_eq(world.served.id, "acme")
			helpers.assert_eq(world.served.use, "chat")
			world.entry.model, world.default_model = "", "shipped"
			helpers.assert_eq(world.engine.get_prediction_model(), "shipped")
			world.default_model = ""
			local logs = #world.logs
			helpers.assert_nil(world.engine.get_prediction_model())
			helpers.assert_eq(#world.logs, logs, "the menu's question logs nothing")
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): API entry 'e1' names no model."))
			world.default_model = nil
			helpers.assert_nil(world.engine.get_prediction_model())
			world.provider = false
			helpers.assert_nil(world.engine.get_prediction_model(), "an unknown provider has no default")
			world.entry.model = "own"
			helpers.assert_eq(world.engine.get_prediction_model(), "own")
			world.provider, world.serves = nil, false
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): API entry 'e1' is no chat model"))
			world.entry = nil
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): the API backend is selected but no API entry is"))
		end)
		for _, name in ipairs({ "ai.engine.settings.api_entries" }) do
			with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
				package.loaded[name] = nil
				package.preload[name] = function() error("missing") end
				local ok, module = pcall(world.engine.resolve_backend)
				package.preload[name] = nil
				helpers.assert_eq(ok, true)
				helpers.assert_nil(module)
			end)
		end
	end)

	helpers.it("Ollama's request goes to the profile's address with a runtime receipt", function()
		with_engine(nil, function(world)
			local module, origin, model, receipt = world.engine.resolve_backend()
			helpers.assert_eq(module, world.ollama)
			helpers.assert_eq(origin, "http://ollama")
			helpers.assert_eq(model, "m1")
			helpers.assert_eq(world.engine.runtime_response_current(receipt, origin), true)
			world.base_url = nil
			local _, fallback = world.engine.resolve_backend()
			local Bridge = require("ai.engine.bridge")
			helpers.assert_eq(fallback, Bridge.resolve_base_url())
			local resolve = Bridge.resolve_base_url
			Bridge.resolve_base_url = function() return nil end
			_, fallback = world.engine.resolve_backend()
			Bridge.resolve_base_url = resolve
			helpers.assert_eq(fallback, "", "no address at all")
			world.model = nil
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): No model selected"))
			world.model = "m1"
			world.profiles.get_base_url = function() world.engine.stop_runtime(); return "http://ollama" end
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): originating managed runtime changed."))
		end)
		with_engine(nil, function(world)
			package.loaded["ai.engine.api.api_ollama"] = nil
			package.preload["ai.engine.api.api_ollama"] = function() error("missing") end
			local ok, module = pcall(world.engine.resolve_backend)
			local operation = world.engine.warmup_request({}, function() end)
			package.preload["ai.engine.api.api_ollama"] = nil
			helpers.assert_eq(ok, true)
			helpers.assert_nil(module)
			helpers.assert_nil(operation)
			helpers.assert_true(world.logged("warn: predict(): Ollama API not available."))
		end)
	end)
end)

helpers.describe("engine runtime: where a prediction is sent, part 2", function()
	helpers.it("a warmup loads the selected local model only while it could answer", function()
		with_engine(nil, function(world)
			local target = world.engine.warmup_target()
			helpers.assert_eq(target.origin, "http://ollama")
			helpers.assert_eq(target.model, "m1")
			helpers.assert_eq(world.engine.runtime_response_current(target.receipt, target.origin), true)
			local function on_done() end
			helpers.assert_eq(world.engine.warmup_request(target, on_done), "operation")
			helpers.assert_eq(world.warmed.origin, "http://ollama")
			helpers.assert_eq(world.warmed.model, "m1")
			helpers.assert_eq(world.warmed.receipt, target.receipt)
			helpers.assert_eq(world.warmed.on_done, on_done)
			world.model = nil
			local logs = #world.logs
			helpers.assert_nil(world.engine.warmup_target())
			helpers.assert_eq(#world.logs, logs, "a warmup that has nothing to load is silent")
			for _, model in ipairs({ "", 7 }) do
				world.model = model
				helpers.assert_nil(world.engine.warmup_target())
			end
			world.model = "m1"
			for _, origin in ipairs({ "", 7 }) do
				world.base_url = origin
				helpers.assert_nil(world.engine.warmup_target())
			end
			world.base_url, world.paused = "http://ollama", true
			helpers.assert_nil(world.engine.warmup_target())
			world.paused = false
			world.engine.set_backend("api")
			world.entry = { id = "e", provider = "acme", model = "own" }
			helpers.assert_nil(world.engine.warmup_target())
			world.engine.set_backend("ollama")
			helpers.assert_not_nil(world.engine.warmup_target())
			world.engine.disable()
			helpers.assert_nil(world.engine.warmup_target())
			helpers.assert_eq(world.engine.health_status(), "warming")
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				helpers.assert_nil(world.engine.warmup_target(), "case " .. index)
			end)
		end
	end)
end)
