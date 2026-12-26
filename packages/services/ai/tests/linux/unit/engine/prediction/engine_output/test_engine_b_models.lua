--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_models.lua

--- ==============================================================================
--- MODULE: Engine Runtime, Models And Settings
--- DESCRIPTION:
--- Selecting, downloading, removing and repairing local models, and the
--- engine's small settings.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine = World.with_engine
local CLOSINGS = Core.CLOSINGS

helpers.describe("engine runtime: the local models", function()
	helpers.it("reads the profiles, and nothing from profiles without the reader", function()
		with_engine(nil, function(world)
			helpers.assert_eq(#world.engine.get_models(), 2)
			helpers.assert_eq(#world.engine.get_cached_models(), 1)
			local models, known, identity = world.engine.get_cached_models_status()
			helpers.assert_eq(#models, 1)
			helpers.assert_eq(known, true)
			helpers.assert_eq(identity, "identity")
			helpers.assert_eq(world.engine.get_current_model(), "m1")
			helpers.assert_eq(world.engine.get_base_url(), "http://ollama")
			helpers.assert_eq(world.engine.refresh_models(), "refreshed")
			for _, name in ipairs({ "get_models", "get_cached_models", "get_cached_models_status", "get_current_model",
				"get_base_url", "refresh_models" }) do
				world.profiles[name] = nil
			end
			helpers.assert_eq(#world.engine.get_models(), 0)
			helpers.assert_eq(#world.engine.get_cached_models(), 0)
			models, known = world.engine.get_cached_models_status()
			helpers.assert_eq(#models, 0)
			helpers.assert_eq(known, false)
			helpers.assert_nil(world.engine.get_current_model())
			helpers.assert_nil(world.engine.get_base_url())
			helpers.assert_nil(world.engine.refresh_models())
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				local revision = world.engine.streaming_revision()
				helpers.assert_eq(world.engine.refresh_models(), false, "case " .. index)
				helpers.assert_eq(world.engine.set_model("m2"), false)
				helpers.assert_eq(world.engine.download_model("m2", "M2"), false)
				helpers.assert_eq(world.engine.delete_model("m2", function() end), false)
				helpers.assert_nil(world.set)
				helpers.assert_eq(#world.downloads + #world.deletes, 0)
				helpers.assert_eq(world.engine.streaming_revision(), revision, "a refusal revokes nothing")
			end)
		end
	end)
end)

helpers.describe("engine runtime: the local models, part 2", function()
	helpers.it("selecting a model writes it with its source, then warms it", function()
		with_engine(nil, function(world)
			local revision = world.engine.streaming_revision()
			world.engine.translate_selection("de")
			local sent = #world.chats
			helpers.assert_eq(world.engine.set_model("m2"), true)
			helpers.assert_eq(world.set.name, "m2")
			helpers.assert_eq(world.set.source.status, "ok")
			helpers.assert_eq(world.set.current, true)
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(world.cancels.ollama, sent)
			helpers.assert_eq(world.warmups[1], "model selected")
			world.set_result = false
			helpers.assert_eq(world.engine.set_model("m3"), false)
			helpers.assert_eq(#world.warmups, 1)
			world.profiles.set_model = nil
			helpers.assert_eq(world.engine.set_model("m3"), false)
		end)
		for index, interrupt in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.cancel() end,
			function(world) world.engine.stop_runtime() end }) do
			with_engine(nil, function(world)
				world.on_set_model = function() interrupt(world) end
				helpers.assert_eq(world.engine.set_model("m2"), false, "case " .. index)
				helpers.assert_eq(#world.warmups, 0)
			end)
			with_engine(nil, function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths) interrupt(world); return many(paths) end
				helpers.assert_eq(world.engine.set_model("m2"), false, "case " .. index)
				helpers.assert_nil(world.set, "nothing is written once interrupted")
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.admission_cancel = false
			helpers.assert_eq(world.engine.set_model("m2"), false)
			helpers.assert_nil(world.set)
		end)
	end)
end)

helpers.describe("engine runtime: the local models, part 3", function()
	helpers.it("a finished download lists the models again and selects the installed tag", function()
		with_engine(nil, function(world)
			local done = {}
			helpers.assert_eq(world.engine.download_model("m2", "M2", function(...) done[#done + 1] = { ... } end), true)
			local download = world.downloads[1]
			helpers.assert_eq(download.base_url, "http://ollama")
			helpers.assert_eq(download.tag, "m2")
			helpers.assert_eq(download.label, "M2")
			helpers.assert_eq(download.current(), true)
			download.on_done(true, "m2:latest")
			helpers.assert_eq(world.refreshed, 1)
			helpers.assert_eq(world.set.name, "m2:latest")
			helpers.assert_eq(#done, 1)
			helpers.assert_eq(done[1][1], true)
			helpers.assert_eq(done[1][2], "m2:latest")
			download.on_done(true, "m2:latest")
			helpers.assert_eq(#done, 1, "its own selection retired the download")
		end)
		local failures = {
			{ function() end, succeeded = false, refreshed = 0 },
			{ function(world) world.set_result = false end, succeeded = true, refreshed = 1 },
			{ function(world) world.profiles.refresh_models_after_mutation = nil end, succeeded = true, refreshed = 0 },
		}
		for index, case in ipairs(failures) do
			with_engine(nil, function(world)
				local done = {}
				world.engine.download_model("m2", "M2", function(...) done[#done + 1] = { ... } end)
				case[1](world)
				world.downloads[1].on_done(case.succeeded, "m2")
				helpers.assert_eq(done[1][1], false, "case " .. index)
				helpers.assert_eq(world.refreshed, case.refreshed)
			end)
		end
		with_engine(nil, function(world)
			world.engine.download_model("m2", "M2")
			world.downloads[1].on_done(true, "m2")
			helpers.assert_eq(world.set.name, "m2", "without a callback")
			world.download_result = false
			helpers.assert_eq(world.engine.download_model("m2", "M2"), false)
			world.base_url = nil
			helpers.assert_eq(world.engine.download_model("m2", "M2"), false)
			helpers.assert_eq(#world.downloads, 2)
			world.base_url = "http://ollama"
			package.loaded["ai.engine.local_servers.model_download"].start = nil
			helpers.assert_eq(world.engine.download_model("m2", "M2"), false)
		end)
	end)
end)

helpers.describe("engine runtime: the local models, part 4", function()
	helpers.it("a transfer that outlived its engine state changes nothing", function()
		for index, interrupt in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.cancel() end,
			function(world) world.engine.stop_runtime() end }) do
			with_engine(nil, function(world)
				local done = 0
				world.engine.download_model("m2", "M2", function() done = done + 1 end)
				world.engine.delete_model("m1", function() done = done + 1 end)
				interrupt(world)
				helpers.assert_eq(world.downloads[1].current(), false, "case " .. index)
				helpers.assert_eq(world.deletes[1].current(), false)
				world.downloads[1].on_done(true, "m2")
				world.downloads[1].on_done(false, "m2")
				world.deletes[1].on_done(true, "m1")
				helpers.assert_eq(done + world.refreshed, 0, "case " .. index)
				helpers.assert_nil(world.set)
			end)
			with_engine(nil, function(world)
				local done = 0
				world.engine.download_model("m2", "M2", function() done = done + 1 end)
				world.on_refresh = function() interrupt(world) end
				world.downloads[1].on_done(true, "m2")
				helpers.assert_nil(world.set, "case " .. index)
				helpers.assert_eq(done, 0)
			end)
			with_engine(nil, function(world)
				local done = 0
				world.engine.delete_model("m1", function() done = done + 1 end)
				world.on_refresh = function() interrupt(world) end
				world.deletes[1].on_done(true, "m1")
				helpers.assert_eq(done, 0, "case " .. index)
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				local done = 0
				world.engine.download_model("m2", "M2", function() done = done + 1 end)
				world.on_set_model = function() close(world) end
				world.downloads[1].on_done(true, "m2")
				helpers.assert_eq(done, 0, "case " .. index)
			end)
			with_engine(nil, function(world)
				world.profiles.get_base_url = function() close(world); return "http://ollama" end
				helpers.assert_eq(world.engine.download_model("m2", "M2"), false, "case " .. index)
				helpers.assert_eq(#world.downloads, 0)
			end)
		end
	end)
end)

helpers.describe("engine runtime: the local models, part 5", function()
	helpers.it("a removal lists the models again and reports Ollama's answer", function()
		with_engine(nil, function(world)
			local done = {}
			local function on_done(...) done[#done + 1] = { ... } end
			helpers.assert_eq(world.engine.delete_model("m1", on_done), true)
			local removal = world.deletes[1]
			helpers.assert_eq(removal.base_url, "http://ollama")
			helpers.assert_eq(removal.tag, "m1")
			helpers.assert_eq(removal.current(), true)
			removal.on_done(false, "m1", "in use")
			helpers.assert_eq(world.refreshed, 0)
			helpers.assert_eq(done[1][1], false)
			helpers.assert_eq(done[1][2], "m1")
			helpers.assert_eq(done[1][3], "in use")
			removal.on_done(true, "m1")
			helpers.assert_eq(world.refreshed, 1)
			helpers.assert_eq(done[2][1], true)
			helpers.assert_nil(world.set, "the selection is left alone")
			world.profiles.refresh_models_after_mutation = nil
			removal.on_done(true, "m1")
			helpers.assert_eq(#done, 3)
			world.delete_result = false
			helpers.assert_eq(world.engine.delete_model("m1", on_done), false)
			helpers.assert_eq(world.engine.delete_model("m1"), false, "an answer nobody waits for")
			world.base_url = nil
			helpers.assert_eq(world.engine.delete_model("m1", on_done), false)
			helpers.assert_eq(#world.deletes, 2)
		end)
	end)

	helpers.it("cancels its transfers through their owners", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.cancel_model_download(), true)
			helpers.assert_eq(world.engine.cancel_model_delete(), true)
			world.transfers, world.delete_cancel = "later", false
			helpers.assert_eq(world.engine.cancel_model_download(), false)
			helpers.assert_eq(world.engine.cancel_model_delete(), false)
			package.loaded["ai.engine.local_servers.model_download"].shutdown = nil
			helpers.assert_eq(world.engine.cancel_model_download(), true, "an owner without a transfer")
			package.loaded["ai.engine.local_servers.model_download"] = nil
			package.preload["ai.engine.local_servers.model_download"] = function() error("missing") end
			local cancelled = world.engine.cancel_model_download()
			local started = world.engine.download_model("m2", "M2")
			package.preload["ai.engine.local_servers.model_download"] = nil
			helpers.assert_eq(cancelled, true)
			helpers.assert_eq(started, false)
		end)
	end)

	helpers.it("a model that could not be loaded is pulled again, once told", function()
		local failure = { reason = "model_load_failed", model = "m1", base_url = "http://ollama" }
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.repair_model({ reason = "model_missing", model = "m1", base_url = "u" }), false)
			helpers.assert_eq(#world.app_sent, 0)
			helpers.assert_eq(world.engine.repair_model(failure), true)
			helpers.assert_eq(world.app_sent[1].text, "repair m1")
			helpers.assert_eq(world.app_sent[1].title, "<ollama.model_repair_title>")
			helpers.assert_eq(world.app_sent[1].level, "info")
			helpers.assert_eq(world.logged("repair notice was not shown"), false)
			helpers.assert_eq(world.downloads[1].tag, "m1")
			helpers.assert_eq(world.downloads[1].label, "m1")
			world.downloads[1].on_done(false, "m1")
			helpers.assert_true(world.logged("error: The repair pull"))
			world.downloads[1].on_done(true, "m1")
			helpers.assert_true(world.logged("info: The model Ollama could not load was pulled again."))
			world.app_sent_result, world.download_result = false, false
			helpers.assert_eq(world.engine.repair_model(failure), false)
			helpers.assert_true(world.logged("warn: The model repair notice was not shown."))
		end)
		with_engine(nil, function(world)
			package.loaded["platform.focus.application_notifier"].send = function() error("no bus") end
			helpers.assert_eq(world.engine.repair_model(failure), true, "the repair does not depend on its notice")
			helpers.assert_true(world.logged("warn: The model repair notice was not shown."))
		end)
	end)
end)

helpers.describe("engine runtime: small settings", function()
	helpers.it("keeps the triggers it can use", function()
		with_engine(nil, function(world)
			local before = world.engine.get_triggers()
			for _, refused in ipairs({ "//", {}, { "", 4 } }) do
				helpers.assert_eq(world.engine.set_triggers(refused), false)
			end
			helpers.assert_eq(world.engine.get_triggers(), before)
			helpers.assert_eq(world.engine.set_triggers({ "??", "", 7, "!!" }), true)
			helpers.assert_eq(table.concat(world.engine.get_triggers(), "|"), "??|!!")
			for _, close in ipairs(CLOSINGS) do
				close(world)
				helpers.assert_eq(world.engine.set_triggers({ "x" }), false)
				helpers.assert_eq(#world.engine.get_triggers(), 2)
			end
		end)
	end)

	helpers.it("limits the tokens to a whole positive number", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.get_max_tokens(), require("ai.engine.prediction.prompt_builder_core").DEFAULT_MAX_TOKENS)
			for _, refused in ipairs({ "x", 0, 0.9, -4, math.huge, 0 / 0 }) do
				helpers.assert_eq(world.engine.set_max_tokens(refused), false)
			end
			helpers.assert_eq(world.engine.set_max_tokens(1), true)
			helpers.assert_eq(world.engine.get_max_tokens(), 1)
			helpers.assert_eq(world.engine.set_max_tokens("20.7"), true)
			helpers.assert_eq(world.engine.get_max_tokens(), 20)
		end)
	end)

	helpers.it("reads and writes the generation settings through their owners", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.set_temperature("0.4"), true)
			helpers.assert_eq(world.engine.get_temperature(), 0.4)
			helpers.assert_eq(world.engine.set_max_context(400), true)
			helpers.assert_eq(world.engine.get_max_context(), 400)
			helpers.assert_eq(world.engine.set_trigger_setting("debounce_ms", 700), true)
			helpers.assert_eq(world.engine.get_trigger_setting("debounce_ms"), 700)
			helpers.assert_eq(#world.engine.get_stop_sequences(), 0)
			helpers.assert_eq(world.engine.is_auto_inject(), false)
			local Settings = require("ai.engine.settings.settings")
			Settings.get = function() return nil end
			helpers.assert_eq(world.engine.get_temperature(), require("ai.engine.bridge").DEFAULT_TEMPERATURE)
		end)
	end)

	helpers.it("a pending trigger counts as predicting", function()
		with_engine({ prefs = { ["llm.trigger.debounce_ms"] = 500 } }, function(world)
			helpers.assert_eq(world.engine.is_predicting(), false)
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.engine.is_predicting(), true)
			world.engine.dismiss()
			helpers.assert_eq(world.engine.is_predicting(), true, "dismissing leaves the trigger armed")
			world.engine.withdraw()
			helpers.assert_eq(world.engine.is_predicting(), false)
		end)
	end)
end)
