--- tests/unit/ai/engine/remote_api/test_remote_availability_verdicts.lua

--- ==============================================================================
--- MODULE: Remote Availability Verdicts And Admission (macOS)
--- DESCRIPTION:
--- Pins the one verdict an availability check answers, the script pause states
--- that refuse new work, and how a provider's uses and a retired provider's
--- entries are reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local entry, recorder = Cases.entry, Cases.recorder

local MODELS = '{"data":[{"id":"m1"}]}'




-- =========================================
-- =========================================
-- ======= 1/ Availability Verdicts ========
-- =========================================
-- =========================================

--- Starts an availability check and records its three outcomes.
local function check(world, with_cancelled)
	local verdicts = {}
	local accepted = world.remote.check_availability(nil,
		function(...) verdicts[#verdicts + 1] = { "available", ... } end,
		function(...) verdicts[#verdicts + 1] = { "missing", select("#", ...), ... } end,
		with_cancelled ~= false and function(...) verdicts[#verdicts + 1] = { "cancelled", ... } end or nil)
	return verdicts, accepted
end

helpers.describe("remote identity: availability verdicts", function()
	helpers.it("answers one verdict: available, refused with its status, or silent", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local verdicts, accepted = check(world)
			helpers.assert_eq(accepted, true)
			world.reply(world.last(), 200, MODELS)
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq(verdicts, { { "available" } })
			verdicts = check(world)
			world.reply(world.last(), 401, "{}")
			helpers.assert_eq(verdicts, { { "missing", 2, false, 401 } })
			verdicts = check(world)
			world.last().done({ ok = false, status = 0, body = "" })
			helpers.assert_eq(verdicts, { { "missing", 2, true, 0 } })
			verdicts = check(world)
			world.last().done("no response table")
			helpers.assert_eq(verdicts, { { "missing", 2, false } })
			verdicts = check(world)
			world.last().done({ ok = false, status = "503" })
			helpers.assert_eq(verdicts, { { "missing", 2, false } }, "only a number is a status")
		end)
	end)

	helpers.it("ends as cancelled when superseded or when the identity changes", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local first = check(world)
			local second = check(world)
			helpers.assert_eq(first, { { "cancelled", "superseded" } })
			world.reply(world.requests[1], 200, MODELS)
			helpers.assert_eq(#first, 1)
			world.remote.set_active_entry_id("")
			helpers.assert_eq(second, { { "cancelled", "identity_changed" } })
			world.reply(world.requests[2], 200, MODELS)
			helpers.assert_eq(#second, 1)
		end)
	end)

	helpers.it("needs no cancellation callback, and never calls the missing one instead", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local verdicts = check(world, false)
			world.remote.set_active_entry_id("")
			helpers.assert_eq(verdicts, {})
			world.remote.set_active_entry_id("a")
			helpers.assert_eq(world.remote.check_availability(nil, nil, nil, nil), true)
			world.reply(world.last(), 200, MODELS)
			helpers.assert_eq(world.remote.check_availability(nil, nil, nil, nil), true)
			world.reply(world.last(), 500, "{}")
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("a verdict without its callback is never told as a cancellation", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local cancelled = 0
			for _, status in ipairs({ 200, 500 }) do
				world.remote.check_availability(nil, nil, nil, function() cancelled = cancelled + 1 end)
				world.reply(world.last(), status, MODELS)
			end
			helpers.assert_eq(cancelled, 0)
		end)
	end)

	helpers.it("the identity that ended a check leaves the next check its own owner", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			local inner
			world.remote.check_availability(nil, function() end, function() end, function()
				if not inner then inner = check(world) end
			end)
			world.remote.set_active_entry_id("b")
			helpers.assert_type(inner, "table")
			helpers.assert_eq(#inner, 1, "a check started while the identity changes ends too")
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Script Pause State ===========
-- =========================================
-- =========================================

helpers.describe("remote identity: the script pause state admits or refuses work", function()
	--- Whether an availability check and a resolution are admitted right now.
	local function admitted(world)
		local done, calls = recorder()
		world.remote.resolve_active_entry(done)
		local _, accepted = check(world)
		helpers.assert_eq(calls[1][1], accepted, "both paths read the same state")
		if accepted == false then helpers.assert_eq(calls[1][3], "resolver_quiesced") end
		return accepted
	end

	helpers.it("runs without a script control, or with one that exposes no state", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			package.loaded["shortcuts.engine.script_control"] = nil
			helpers.assert_eq(admitted(world), true)
			package.loaded["shortcuts.engine.script_control"] = true
			helpers.assert_eq(admitted(world), true)
			package.loaded["shortcuts.engine.script_control"] = {}
			helpers.assert_eq(admitted(world), true)
			package.loaded["shortcuts.engine.script_control"] = { get_pause_epoch = function() return 3 end }
			helpers.assert_eq(admitted(world), true)
		end)
	end)

	helpers.it("refuses while paused and while the state cannot be read", function()
		World.with(nil, function(world)
			world.select(entry("a"))
			helpers.assert_eq(admitted(world), true)
			for _, state in ipairs({ { paused = true, epoch = 0 }, { paused = "throw", epoch = 0 }, { paused = "yes", epoch = 0 },
				{ paused = false, epoch = "throw" }, { paused = false, epoch = "7" } }) do
				world.paused, world.epoch = state.paused, state.epoch
				local sent = #world.requests
				helpers.assert_eq(admitted(world), false, tostring(state.paused) .. "/" .. tostring(state.epoch))
				helpers.assert_eq(#world.requests, sent)
			end
			world.paused, world.epoch = false, 0
			helpers.assert_eq(admitted(world), true)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Uses And Retired Providers ===
-- =========================================
-- =========================================

helpers.describe("remote identity: uses and retired providers", function()
	helpers.it("tells the metrics engine of a failed request", function()
		World.with(nil, function(world)
			local failures = {}
			require("metrics.engine").log_llm_failed = function(_, _, detail) failures[#failures + 1] = detail.failure_reason end
			world.select(entry("a"))
			world.remote.request_raw(nil, "sys", "text", "", 0, 8, function() end, function() end)
			world.reply(world.last(), 500, "{}")
			helpers.assert_eq(failures, { "http_500" })
		end)
	end)

	helpers.it("answers the uses of one provider and lists those serving a use", function()
		World.with(nil, function(world)
			helpers.assert_eq(world.remote.provider_serves("openai", "vision"), true)
			helpers.assert_eq(world.remote.provider_serves("typesafe", "vision"), false)
			helpers.assert_eq(world.remote.provider_serves("unknown", "vision"), false)
			local ids = world.remote.provider_ids("system2")
			helpers.assert_eq(ids[1], world.remote.PROVIDER_ORDER[1])
			for _, id in ipairs(ids) do helpers.assert_true(id ~= "typesafe") end
		end)
	end)

	helpers.it("names each retired provider entry once, and another entry again", function()
		World.with(nil, function(world)
			local function warm(id, provider)
				world.remote.set_entries({ entry(id, "k", { provider = provider, model = "m" }) })
				world.remote.set_active_entry_id(id)
				helpers.assert_eq(world.remote.warmup("m"), false)
			end
			warm("a", "gone")
			world.remote.warmup("m")
			helpers.assert_eq(world.logged("warn", "API entry 'gone/m' names provider 'gone'"), 1)
			warm("b", "gone")
			helpers.assert_eq(world.logged("warn", "API entry 'gone/m' names provider 'gone'"), 2, "another entry")
			warm("bg", "one")
			warm("b", "gone")
			helpers.assert_eq(world.logged("warn", "API entry 'gone/m' names provider 'gone'"), 2, "still once")
			helpers.assert_eq(world.logged("warn", "API entry 'one/m' names provider 'one'"), 1, "ids and providers never run together")
			warm("a", "also_gone")
			helpers.assert_eq(world.logged("warn", "API entry 'also_gone/m' names provider 'also_gone'"), 1)
		end)
	end)
end)
