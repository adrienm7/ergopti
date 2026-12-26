--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_lifetime_guards.lua

--- ==============================================================================
--- MODULE: Engine Runtime, Each End Of Its Authority
--- DESCRIPTION:
--- The daemon's shutdown and a settings transaction each end the engine's
--- authority on their own: models, backends, API selections and the receipts of
--- requests in flight are all refused under either, and a receipt dies with the
--- app lifetime it was taken in.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine, BACKEND = World.with_engine, World.BACKEND

local ENDINGS = { shutdown = Core.CLOSINGS[2], ["settings transaction"] = Core.CLOSINGS[1] }
local API = { prefs = { [BACKEND] = "api" } }

--- What each entry point answers once the authority has ended.
local REFUSALS = {
	{ name = "set_model", call = function(w) return w.engine.set_model("m2") end, answer = false },
	{ name = "refresh_models", call = function(w) return w.engine.refresh_models() end, answer = false },
	{ name = "download_model", call = function(w) return w.engine.download_model("m2", "M2") end, answer = false },
	{ name = "set_backend", call = function(w) return w.engine.set_backend("api") end, answer = false },
	{ name = "begin_api_selection", opts = API, call = function(w) return w.engine.begin_api_selection() end },
	{ name = "capture_runtime_response", call = function(w) return w.engine.capture_runtime_response() end },
}

helpers.describe("engine runtime: each end of its authority", function()
	for ending, finish in pairs(ENDINGS) do
		helpers.it("refuses every change after the " .. ending .. ", writing nothing", function()
			for _, case in ipairs(REFUSALS) do
				with_engine(case.opts, function(world)
					local receipt = world.engine.capture_runtime_response()
					finish(world)
					local warmups = #world.warmups
					helpers.assert_eq(case.call(world), case.answer, case.name)
					helpers.assert_eq({ world.set, #world.downloads, #world.warmups }, { nil, 0, warmups }, case.name)
					helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), false, case.name)
				end)
			end
		end)
	end

	helpers.it("a receipt of a request dies with the app lifetime", function()
		with_engine(nil, function(world)
			local receipt = world.engine.capture_runtime_response()
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), true)
			world.engine.stop_runtime()
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), false)
		end)
	end)

	helpers.it("a backend change stops at the admission that says no or ends the engine", function()
		for index, admit in ipairs({
			function(world) return function(phase) if phase == "before" then Core.CLOSINGS[2](world) end return true end end,
			function(world) return function(phase) if phase == "before" then Core.CLOSINGS[1](world) end return true end end,
			function(world) return function(phase) if phase == "after" then Core.CLOSINGS[2](world) end return true end end,
			function(world) return function(phase) if phase == "after" then Core.CLOSINGS[1](world) end return true end end,
			function() return function(phase) return phase ~= "after" end end,
			function() return "not a function" end,
		}) do
			with_engine(nil, function(world)
				local writes = world.preferences.writes and #world.preferences.writes or 0
				helpers.assert_eq(world.engine.set_backend("api", admit(world)), false, "case " .. index)
				helpers.assert_eq(world.preferences.get_many({ BACKEND })[BACKEND], "ollama", "case " .. index)
				helpers.assert_eq(world.preferences.writes and #world.preferences.writes or 0, writes)
			end)
		end
	end)

	helpers.it("an API selection is refused to a source check that is none", function()
		with_engine(API, function(world)
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function() return true end), true)
			for _, source in ipairs({ "yes", function() return false end, function() error("gone") end }) do
				helpers.assert_eq(world.engine.api_selection_is_current(receipt, source), false)
			end
		end)
	end)

	helpers.it("a selection finished under another owner of the configuration is refused", function()
		with_engine(API, function(world)
			local receipt = world.engine.begin_api_selection()
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), false)
		end)
	end)
end)
