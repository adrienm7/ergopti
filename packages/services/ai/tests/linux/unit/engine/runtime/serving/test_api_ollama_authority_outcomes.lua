--- tests/unit/ai/engine/runtime/serving/test_api_ollama_authority_outcomes.lua

--- ==============================================================================
--- MODULE: Linux Ollama Runtime Authority Outcomes
--- DESCRIPTION:
--- What a stale or reentered request of the real Ollama backend is allowed to
--- send and publish, under a controlled runtime authority.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.ollama_outcomes_world")

local URL = World.URL
local ENGINE = World.ENGINE
local OK = World.OK
local begin = World.begin
local record = World.record
local case = World.case

helpers.describe("Ollama runtime authority", function()
	case("asks the authority about the caller's receipt and origin", function(api, world)
		begin(api, { runtime_response = "caller-receipt" })
		helpers.assert_eq(world.seen_receipt, "caller-receipt")
		helpers.assert_eq(world.seen_origin, URL)
		api.cancel()
		begin(api)
		helpers.assert_eq(world.seen_receipt, "fresh-receipt", "without one, the receipt captured at the call")
	end)

	case("sends nothing on anything but an explicit true from the authority", function(api, world)
		world.current = "yes"
		helpers.assert_eq(begin(api).sent, false)
		helpers.assert_eq(#world.posts, 0)
	end)

	case("a refused call neither validates nor cancels the request in flight", function(api, world)
		begin(api)
		world.current = false
		helpers.assert_eq(begin(api, { candidate = { index = 0 } }).sent, false)
		helpers.assert_eq(#world.cancels, 0)
		helpers.assert_true(api.is_active())
	end)

	for _, stage in ipairs({ { 2, "after the endpoint is built" }, { 3, "at dispatch" } }) do
		case("sends nothing when authority is lost " .. stage[2], function(api, world)
			local checks = 0
			world.on_check = function() checks = checks + 1; return checks < stage[1] end
			helpers.assert_eq(begin(api).sent, false)
			helpers.assert_eq(#world.posts, 0)
			if stage[1] == 2 then helpers.assert_eq(api.is_active(), false, "never admitted") end
		end)
	end

	local tampering = {
		["the engine module is replaced"] = function() package.loaded[ENGINE] = {} end,
		["the receipt capture is replaced"] = function(world) world.engine.capture_runtime_response = function() end end,
		["the currency check is replaced"] = function(world) world.engine.runtime_response_current = function() return true end end,
	}
	for label, tamper in pairs(tampering) do
		case("publishes nothing, and stops consulting the authority, once " .. label, function(api, world)
			local seen = begin(api)
			local post = world.posts[1]
			local consulted = 0
			world.on_check = function() consulted = consulted + 1 end
			tamper(world)
			helpers.assert_eq(post.opts.authorized(), false)
			post.chunk(record("late", true))
			post.done(OK)
			helpers.assert_eq(consulted, 0)
			helpers.assert_eq(#seen.chunks, 0)
			helpers.assert_eq(#seen.terminals, 0)
		end)

		case("drops a cancellation callback during whose check " .. label, function(api, world)
			local seen = begin(api)
			world.on_check = function() tamper(world); return true end
			helpers.assert_true(api.cancel())
			helpers.assert_eq(#seen.terminals, 0)
		end)
	end

	case("authorises the transport only while the request is current", function(api, world)
		begin(api)
		local authorized = world.posts[1].opts.authorized
		helpers.assert_eq(authorized(), true)
		world.current = false
		helpers.assert_eq(authorized(), false)
		world.current = true
		api.cancel()
		helpers.assert_eq(authorized(), false)
	end)
end)

helpers.describe("Ollama stale and reentered completions", function()
	case("ignores bytes received while not current", function(api, world)
		local seen = begin(api)
		local post = world.posts[1]
		world.current = false
		post.chunk(record("lost", true))
		world.current = true
		post.done(OK)
		helpers.assert_eq(seen.terminals[1].err, "Ollama stream ended before its terminal marker")
	end)

	case("leaves a partial record unparsed when completion arrives while not current", function(api, world)
		local seen = begin(api)
		local post = world.posts[1]
		post.chunk((record("kept", true):gsub("\n$", "")))
		world.current = false
		post.done(OK)
		helpers.assert_eq(#seen.terminals, 0)
		world.current = true
		post.done(OK)
		helpers.assert_eq(seen.terminals[1].text, "kept")
		helpers.assert_nil(seen.terminals[1].err)
	end)

	case("keeps the request when its last chunk observer loses authority", function(api, world)
		local terminals = 0
		api.chat(URL, "m", {}, {}, function() world.current = false end, function() terminals = terminals + 1 end)
		world.posts[1].chunk((record("x", true):gsub("\n$", "")))
		world.posts[1].done(OK)
		helpers.assert_eq(terminals, 0)
		helpers.assert_true(api.is_active(), "a stale completion does not retire the request")
	end)

	case("keeps the request when authority is lost while the latency is judged", function(api, world)
		local PerfBudget = require("core.logger.engine.perf_budget")
		local judge = PerfBudget.judge
		PerfBudget.judge = function() world.current = false end
		local ok, err = pcall(function()
			local seen = begin(api)
			world.posts[1].chunk(record("x", true))
			world.posts[1].done(OK)
			helpers.assert_eq(#seen.terminals, 0)
			helpers.assert_true(api.is_active())
		end)
		PerfBudget.judge = judge
		assert(ok, err)
	end)

	case("delivers no terminal callback for a cancellation once stale", function(api, world)
		local seen = begin(api)
		world.current = false
		helpers.assert_true(api.cancel())
		helpers.assert_eq(#seen.terminals, 0)
		helpers.assert_eq(api.is_active(), false)
	end)
end)

helpers.describe("Ollama checks that reenter the backend", function()
	case("does not deliver a chunk when its check cancels the request", function(api, world)
		local seen = begin(api)
		local checks = 0
		world.on_check = function()
			checks = checks + 1
			-- 1: the transport callback's gate; 2: the gate of the parsed content
			if checks == 2 then world.on_check = nil; api.cancel() end
		end
		world.posts[1].chunk(record("late", false))
		helpers.assert_eq(#seen.chunks, 0)
		helpers.assert_eq(seen.terminals[1].err, "cancelled")
	end)

	case("drops a terminal callback whose check admitted a successor", function(api, world)
		local seen = begin(api)
		local successor
		-- The first check after the request left the list is the terminal one
		world.on_check = function()
			if not api.is_active() then world.on_check = nil; successor = begin(api) end
		end
		world.posts[1].chunk(record("old", true))
		world.posts[1].done(OK)
		helpers.assert_true(successor ~= nil and successor.sent)
		helpers.assert_eq(#seen.terminals, 0)
		helpers.assert_true(api.is_active())
	end)

	case("drops a terminal callback whose check cancelled another candidate", function(api, world)
		local first = begin(api, { candidate = { group = 1, index = 1 } })
		local second = begin(api, { candidate = { group = 1, index = 2 } })
		local checks = 0
		world.posts[1].chunk(record("a", true))
		world.on_check = function()
			checks = checks + 1
			-- The completion's three gates come first; the terminal check is the fourth
			if checks == 4 then world.on_check = nil; api.cancel() end
		end
		world.posts[1].done(OK)
		helpers.assert_eq(second.terminals[1].err, "cancelled")
		helpers.assert_eq(#first.terminals, 0)
	end)
end)
