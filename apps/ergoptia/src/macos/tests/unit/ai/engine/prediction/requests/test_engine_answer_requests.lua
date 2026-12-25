--- tests/unit/ai/engine/prediction/requests/test_engine_answer_requests.lua

--- ==============================================================================
--- MODULE: Answer Requests And The Test Prediction
--- DESCRIPTION:
--- The plain chat turn of the screen reading and the translation, its admission
--- and its authority until the network call, the exclusion questions other
--- features ask first, and the AI menu's test prediction.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine_requests_fixture")
local Rewrite = require("ai.engine.prediction.rewrite")
local eq = helpers.assert_eq

local PROFILE = { id = "basic", label = "Basic", system_single = "Continue." }
local LABEL = "Screen reading answer"

local function on_raw() end
local function on_fail() end

--- Sends one chat answer request.
--- @param world table
--- @param check function|nil
--- @return boolean
local function ask(world, check)
	return world.engine.request_chat_answer(LABEL, "system", "user", 321, on_raw, on_fail, check)
end

--- The authority the backend asks before its network call.
--- @param world table
--- @return function
local function authority(world) return world.calls_of("core.fetch_raw_text")[1][8] end

helpers.describe("chat answer request", function()
	World.it("sends the caller's prompt, text and budget with the current model", { buffer = "" }, function(world)
		eq(ask(world), true)
		local sent = world.calls_of("core.fetch_raw_text")
		eq(#sent, 1)
		eq({ table.unpack(sent[1], 1, 5) }, { "system", "user", "test-model", 0.35, 321 })
		helpers.assert_true(rawequal(sent[1][6], on_raw) and rawequal(sent[1][7], on_fail), "the caller's own callbacks")
		eq(authority(world)(), true)
		eq(#world.notices(), 0)
	end)

	World.it("refuses without a notice: its admission already showed one", {}, function(world)
		world.core.is_backend_ready = function() return false end
		eq(ask(world), false)
		eq(world.logged("info", LABEL .. " refused (backend_not_ready)."), 1)
		eq(#world.notices(), 0)
		eq(world.count("core.fetch_raw_text"), 0)
	end)

	for label, second in pairs({
		["raises"] = function() error("model store lost") end,
		["answers no text"] = function() return 7 end,
		["answers an empty name"] = function() return "" end,
	}) do
		World.it("stops when the model lookup " .. label .. " after the admission", {}, function(world)
			local asked = 0
			world.core.get_current_model = function()
				asked = asked + 1
				if asked == 1 then return "test-model" end
				return second()
			end
			eq(ask(world), false)
			eq(world.logged("error", LABEL .. " refused: no current model"), 1)
			eq(world.count("core.fetch_raw_text"), 0)
		end)
	end

	World.it("reports a raising dispatch", {}, function(world)
		world.core.fetch_raw_text = function() error("no transport") end
		eq(ask(world), false)
		eq(world.logged("error", LABEL .. " dispatch raised"), 1)
	end)

	World.it("raises on a check that is no function", {}, function(world)
		local ok, err = pcall(ask, world, "yes")
		eq(ok, false)
		helpers.assert_true(tostring(err):find("continuation check must be a function or nil", 1, true) ~= nil)
	end)

	World.it("refuses before the engine is initialised", { skip_init = true }, function(world)
		eq(ask(world), false)
		eq(world.engine.admit_answer_request(LABEL), false)
		eq(world.logged("error", "'request_chat_answer' called before M.init()"), 1)
		eq(world.logged("error", "'admit_answer_request' called before M.init()"), 1)
		eq(#world.calls, 0)
	end)
end)

helpers.describe("chat answer authority", function()
	World.it("ends when the predictions are reset", {}, function(world)
		ask(world)
		world.engine.reset()
		eq(authority(world)(), false)
	end)

	World.it("ends while the driver is suspended", {}, function(world)
		ask(world)
		world.engine.set_runtime_guard(function() return false end)
		eq(authority(world)(), false)
	end)

	World.it("ends when the AI is refused, but not for lack of typed text", {}, function(world)
		ask(world)
		world.state.buffer = ""
		eq(authority(world)(), true, "the text comes from the screen")
		world.core.is_backend_ready = function() return false end
		eq(authority(world)(), false)
	end)

	World.it("ends when the producer's check no longer answers true", {}, function(world)
		local answer = true
		ask(world, function() return answer end)
		eq(authority(world)(), true)
		answer = "yes"
		eq(authority(world)(), false)
	end)

	World.it("ends when the producer's check itself resets the predictions", {}, function(world)
		ask(world, function() world.engine.reset(); return true end)
		eq(authority(world)(), false)
	end)
end)

helpers.describe("answer admission", function()
	World.it("admits without typed text", { buffer = "" }, function(world)
		eq(world.engine.admit_answer_request(LABEL), true)
		eq(#world.notices(), 0)
	end)

	World.it("refuses with the shared notice", { defaults = { llm_enabled = false } }, function(world)
		eq(world.engine.admit_answer_request(LABEL), false)
		eq(world.notices(), { "llm.manual_prediction.disabled" })
		eq(world.logged("info", LABEL .. " refused (disabled)."), 1)
	end)
end)

helpers.describe("focus exclusion questions", function()
	World.it("checks the agent's own list and always the secure fields", {}, function(world)
		world.engine.set_llm_disabled_apps({ { bundleID = "test.fixture" } })
		world.engine.set_llm_url_bar_filter_enabled(true)
		eq(world.engine.is_focus_blocked({}), false, "the prediction's own exclusions are not the agent's")
		local asked = world.calls_of("filter.is_blocked")[1]
		eq(asked[2], {})
		eq(asked[3], false, "URL bars are no refusal")
		eq(asked[4], true, "a password field always is")
		eq(world.engine.is_focus_blocked({ { bundleID = "test.fixture" } }), true)
	end)

	World.it("reads anything but a list as no exclusion", {}, function(world)
		eq(world.engine.is_focus_blocked(nil), false)
		eq(world.engine.is_focus_blocked("test.fixture"), false)
	end)

	World.it("answers the prediction's exclusions to a selection action", {}, function(world)
		eq(world.engine.selection_action_excluded(), false)
		local apps = { { bundleID = "test.fixture" } }
		world.engine.set_llm_disabled_apps(apps)
		world.engine.set_llm_url_bar_filter_enabled(true)
		world.engine.set_llm_secure_field_filter_enabled(false)
		eq(world.engine.selection_action_excluded(), true)
		local asked = world.calls_of("filter.is_blocked")[2]
		eq(asked[2], apps)
		eq(asked[3], true)
		eq(asked[4], false)
	end)

	World.it("answers an exact boolean whatever the filter returns", {}, function(world)
		world.filter.is_blocked = function() return nil end
		eq(world.engine.is_focus_blocked({}), false)
		eq(world.engine.selection_action_excluded(), false)
	end)

	World.it("blocks everything before the engine is initialised", { skip_init = true }, function(world)
		eq(world.engine.is_focus_blocked({}), true)
		eq(world.engine.selection_action_excluded(), true)
		eq(world.logged("error", "'is_focus_blocked' called before M.init()"), 1)
		eq(world.logged("error", "'selection_action_excluded' called before M.init()"), 1)
	end)
end)

local OPTIONS = { buffer = "", active_profile = PROFILE }
local SAMPLE = "llm.test_prediction.sample"

helpers.describe("test prediction", function()
	World.it("sends the sample to the active profile at the test's own temperature", OPTIONS, function(world)
		eq(world.engine.test_prediction(), true)
		local sent = world.calls_of("core.fetch_raw_completion")
		eq(#sent, 1)
		helpers.assert_true(rawequal(sent[1][1], PROFILE))
		eq(sent[1][2], SAMPLE)
		eq(sent[1][3], SAMPLE)
		eq(sent[1][4], "test-model")
		eq(sent[1][5], require("ai.engine.api.common").test_prediction_temperature())
		eq(sent[1][6], Rewrite.max_tokens(SAMPLE))
		eq(sent[1][9](), true, "the request is current")
		eq(world.notices(), { "llm.test_prediction.running" })
		eq(world.logged("info", "Test prediction #1 sent"), 1)
	end)

	World.it("shows the answer with the time it took", OPTIONS, function(world)
		local now = 5e9
		_G.hs.timer.absoluteTime = function() return now end
		package.loaded["core.i18n.engine.i18n"].get = function(key)
			return ({ ["llm.test_prediction.result"] = "{1} in {2}", ["llm.test_prediction.duration_s"] = "{1}.{2} s" })[key] or key
		end
		world.engine.test_prediction()
		now = now + 1000e9
		world.calls_of("core.fetch_raw_completion")[1][7](" a sunny day ")
		local shown = world.calls_of("tooltip.show")
		eq(shown[2][1], "a sunny day in 1000.0 s")
		eq(world.logged("info", "answered (11 byte(s), 1000000 ms)."), 1)
		eq(shown[2][2], true)
		eq(shown[2][3], true)
	end)

	World.it("shows and logs a failure", OPTIONS, function(world)
		world.engine.test_prediction()
		world.calls_of("core.fetch_raw_completion")[1][8]("HTTP 500")
		eq(world.notices()[2], "llm.test_prediction.failed")
		eq(world.logged("warn", "Test prediction #1 failed: HTTP 500."), 1)
	end)

	World.it("refuses with the shared notice", OPTIONS, function(world)
		world.core.is_backend_ready = function() return false end
		eq(world.engine.test_prediction(), false)
		eq(world.notices(), { "llm.manual_prediction.backend_not_ready" })
		eq(world.count("core.fetch_raw_completion"), 0)
	end)

	World.it("drops the answer of an AI refused or suspended meanwhile", OPTIONS, function(world)
		for _, stop in ipairs({
			function() world.engine.set_runtime_guard(function() return false end) end,
			function() world.core.is_backend_ready = function() return false end end,
		}) do
			world.engine.set_runtime_guard(nil)
			world.calls = {}
			world.engine.test_prediction()
			stop()
			local sent = world.calls_of("core.fetch_raw_completion")[1]
			eq(sent[9](), false)
			sent[7]("late answer")
			eq(world.notices(), { "llm.test_prediction.running" })
		end
	end)
end)

helpers.describe("test prediction notices", function()
	World.it("keeps one owner, so a second test drops the first one's answer", OPTIONS, function(world)
		world.engine.test_prediction()
		world.engine.test_prediction()
		local sent = world.calls_of("core.fetch_raw_completion")
		sent[1][7]("first")
		eq(#world.notices(), 2, "only the two running notices")
		sent[2][7]("second")
		eq(#world.notices(), 3)
	end)

	for label, show in pairs({
		["was refused"] = function() return false end,
		["raised"] = function() error("canvas lost") end,
	}) do
		World.it("warns when a notice " .. label .. " and still sends", OPTIONS, function(world)
			world.tooltip.show = show
			eq(world.engine.test_prediction(), true)
			eq(world.logged("warn", "A test prediction notice was not shown"), 1)
		end)
	end

	World.it("does not warn about a shown notice", OPTIONS, function(world)
		world.engine.test_prediction()
		eq(world.level_count("warn"), 0)
	end)

	World.it("refuses before the engine is initialised", { skip_init = true }, function(world)
		eq(world.engine.test_prediction(), false)
		eq(world.logged("error", "'test_prediction' called before M.init()"), 1)
		eq(#world.calls, 0)
	end)
end)
