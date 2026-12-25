--- tests/unit/ai/engine/prediction/requests/test_engine_selection_rewrite.lua

--- ==============================================================================
--- MODULE: Selection Rewrite Request
--- DESCRIPTION:
--- What a tone action sends to the backend, what refuses it, and how a mashed
--- shortcut supersedes the step before it. The answer goes back to the caller
--- unparsed; a refusal never calls it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine_requests_fixture")
local Rewrite = require("ai.engine.prediction.rewrite")
local eq = helpers.assert_eq

local WARMER = { id = "warmer", label = "Warmer", system_single = "REWRITE: warmer" }
local OPTIONS = { profiles = { warmer = WARMER } }
local SOURCE = string.rep("a", 60)

local function noop() end

--- Requests one rewrite.
--- @param world table
--- @param on_raw function|nil
--- @param on_fail function|nil
--- @param check function|nil
--- @return boolean
local function request(world, on_raw, on_fail, check)
	return world.engine.request_selection_rewrite("warmer", SOURCE, on_raw or noop, on_fail, check)
end

--- Asserts one refusal that dispatched nothing.
--- @param world table
--- @param notices table Expected notices.
local function assert_refused(world, notices, check)
	eq(request(world, nil, nil, check), false)
	eq(world.notices(), notices)
	eq(world.count("core.fetch_raw_completion"), 0)
end

helpers.describe("selection rewrite dispatch", function()
	World.it("sends the selection as context and tail with the rewrite budget", OPTIONS, function(world)
		local check = function() return true end
		eq(request(world, nil, nil, check), true)
		local sent = world.calls_of("core.fetch_raw_completion")
		eq(#sent, 1)
		helpers.assert_true(rawequal(sent[1][1], WARMER))
		eq(sent[1][2], SOURCE)
		eq(sent[1][3], SOURCE)
		eq(sent[1][4], "test-model")
		eq(sent[1][5], 0.35, "the user's own temperature")
		eq(sent[1][6], Rewrite.max_tokens(SOURCE))
		helpers.assert_true(rawequal(sent[1][9], check), "the owner is rechecked by the backend too")
		eq(#world.notices(), 0)
		eq(world.count("core.cancel_streaming"), 0, "nothing was in flight")
		eq(world.logged("info", string.format("prepared with 'warmer' (60 byte(s), max tokens: %d).",
			Rewrite.max_tokens(SOURCE))), 1)
	end)

	World.it("needs no owner check and no typed text", { profiles = OPTIONS.profiles, buffer = "" }, function(world)
		eq(request(world), true)
		eq(world.count("core.fetch_raw_completion"), 1)
		eq(#world.notices(), 0)
	end)

	World.it("hands the answer and its result through unchanged", OPTIONS, function(world)
		local got
		request(world, function(...) got = table.pack(...); return "kept" end)
		eq(world.calls_of("core.fetch_raw_completion")[1][7]("answer", 12), "kept")
		eq(got[1], "answer")
		eq(got[2], 12)
	end)

	World.it("hands the failure through unchanged", OPTIONS, function(world)
		local got
		request(world, nil, function(...) got = table.pack(...); return "told" end)
		eq(world.calls_of("core.fetch_raw_completion")[1][8]("timeout"), "told")
		eq(got[1], "timeout")
	end)

	World.it("accepts a failure nobody listens to", OPTIONS, function(world)
		request(world)
		eq(world.calls_of("core.fetch_raw_completion")[1][8]("timeout"), nil)
		request(world)
		eq(world.count("core.cancel_streaming"), 0, "the failed step is no longer in flight")
	end)

	World.it("reports a raising dispatch and leaves nothing in flight", OPTIONS, function(world)
		local fetch = world.core.fetch_raw_completion
		world.core.fetch_raw_completion = function() error("no transport") end
		eq(request(world), false)
		eq(world.logged("error", "Tone rewrite dispatch raised"), 1)
		world.core.fetch_raw_completion = fetch
		eq(request(world), true)
		eq(world.count("core.cancel_streaming"), 0)
	end)
end)

helpers.describe("selection rewrite superseding", function()
	World.it("cancels the step still in flight when the shortcut is pressed again", OPTIONS, function(world)
		request(world)
		eq(request(world), true)
		eq(world.count("core.cancel_streaming"), 1)
		eq(world.logged("info", "Tone rewrite requested again"), 1)
		eq(world.count("core.fetch_raw_completion"), 2)
	end)

	World.it("cancels nothing once the previous step was answered", OPTIONS, function(world)
		request(world)
		world.calls_of("core.fetch_raw_completion")[1][7]("answer")
		request(world)
		eq(world.count("core.cancel_streaming"), 0)
	end)

	World.it("keeps the newer step in flight when the superseded one ends late", OPTIONS, function(world)
		request(world)
		request(world)
		world.calls_of("core.fetch_raw_completion")[1][7]("late")
		request(world)
		eq(world.count("core.cancel_streaming"), 2, "the second step was still running")
	end)

	World.it("forgets the step in flight at a reset", OPTIONS, function(world)
		request(world)
		world.engine.reset()
		world.calls = {}
		request(world)
		eq(world.count("core.cancel_streaming"), 0, "the reset already cancelled it")
	end)
end)

helpers.describe("selection rewrite refusals", function()
	World.it("shows the shared refusal notice", OPTIONS, function(world)
		world.core.is_backend_ready = function() return false end
		assert_refused(world, { "llm.manual_prediction.backend_not_ready" })
		eq(world.logged("info", "Tone rewrite refused (backend_not_ready)."), 1)
	end)

	World.it("refuses silently in an excluded application", OPTIONS, function(world)
		world.engine.set_llm_disabled_apps({ { bundleID = "test.fixture" } })
		assert_refused(world, {})
		eq(world.logged("info", "the AI is excluded"), 1)
	end)

	World.it("applies the user's own field filters", OPTIONS, function(world)
		local apps = { { bundleID = "other.app" } }
		world.engine.set_llm_disabled_apps(apps)
		world.engine.set_llm_url_bar_filter_enabled(true)
		world.engine.set_llm_secure_field_filter_enabled(false)
		request(world)
		local asked = world.calls_of("filter.is_blocked")[1]
		helpers.assert_true(rawequal(asked[1], world.state))
		eq(asked[2], apps)
		eq(asked[3], true)
		eq(asked[4], false)
	end)

	World.it("never replaces a missing ladder profile", {}, function(world)
		assert_refused(world, {})
		eq(world.logged("error", "the built-in profile 'warmer' is missing (nil)."), 1)
	end)

	World.it("reports a raising profile lookup", OPTIONS, function(world)
		world.core.find_profile = function() error("profiles unreadable") end
		assert_refused(world, {})
		eq(world.logged("error", "profiles unreadable"), 1)
	end)

	for label, second in pairs({
		["raises"] = function() error("model store lost") end,
		["answers no text"] = function() return 7 end,
		["answers an empty name"] = function() return "" end,
	}) do
		World.it("stops when the model lookup " .. label .. " after the admission", OPTIONS, function(world)
			local asked = 0
			world.core.get_current_model = function()
				asked = asked + 1
				if asked == 1 then return "test-model" end
				return second()
			end
			assert_refused(world, {})
			eq(world.logged("error", "Tone rewrite refused: no current model"), 1)
		end)
	end
end)

helpers.describe("selection rewrite ownership and contract", function()
	World.it("drops the request when its selection owner is gone", OPTIONS, function(world)
		-- Only an exact true keeps the owner: a truthy answer is no authority
		for _, answer in ipairs({ false, "yes" }) do
			assert_refused(world, {}, function() return answer end)
		end
		eq(world.logged("info", "its selection owner was revoked before dispatch"), 2)
		eq(world.level_count("error"), 0)
	end)

	World.it("drops the request when its owner check raises", OPTIONS, function(world)
		assert_refused(world, {}, function() error("owner lost") end)
		eq(world.logged("error", "Tone rewrite selection guard failed"), 1)
		eq(world.logged("info", "was revoked before dispatch"), 0, "a failure is not reported as a revocation")
	end)

	World.it("does not cancel the step in flight for a revoked owner", OPTIONS, function(world)
		request(world)
		request(world, nil, nil, function() return false end)
		eq(world.count("core.cancel_streaming"), 0)
	end)

	World.it("raises on a call without a text or an answer callback", OPTIONS, function(world)
		local engine = world.engine
		for label, call in pairs({
			["no text"] = function() engine.request_selection_rewrite("warmer", nil, noop) end,
			["an empty text"] = function() engine.request_selection_rewrite("warmer", "", noop) end,
			["no callback"] = function() engine.request_selection_rewrite("warmer", SOURCE, nil) end,
		}) do
			local ok, err = pcall(call)
			eq(ok, false, label)
			helpers.assert_true(tostring(err):find("a source text and an answer callback are required", 1, true) ~= nil, label)
		end
		local ok, err = pcall(engine.request_selection_rewrite, "warmer", SOURCE, noop, nil, true)
		eq(ok, false)
		helpers.assert_true(tostring(err):find("continuation check must be a function or nil", 1, true) ~= nil)
		eq(world.count("core.fetch_raw_completion"), 0)
	end)

	World.it("refuses before the engine is initialised", { profiles = OPTIONS.profiles, skip_init = true }, function(world)
		eq(request(world), false)
		eq(world.logged("error", "'request_selection_rewrite' called before M.init()"), 1)
		eq(#world.calls, 0)
	end)
end)
