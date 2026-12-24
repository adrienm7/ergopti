--- tests/unit/ai/engine/mlx/inference/test_mlx_fetch_sequential.lua

--- ==============================================================================
--- MODULE: MLX dispatcher — one request per prediction
--- DESCRIPTION:
--- Pins the order and options of the successive requests, the attempt budget and
--- its quick retry, the streamed previews, and when the sequence stops.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

local PROFILE = { id = "p" }
local A, B = { to_type = " a" }, { to_type = " b" }
local REFUSED = { status = 401 }

--- Temperature of one candidate, distinct for each index.
local function ladder(index) return index / 10 end

--- Starts one sequence; `request` overrides the defaults.
--- @param world table
--- @param fetch table
--- @param request table|nil
local function dispatch(world, fetch, request)
	request = request or {}
	fetch[request.strategy or "fetch_sequential"]("full", "tail", "m", 0.4, request.tokens or 8, request.count,
		PROFILE, request.on_success == nil and world.on_success or request.on_success,
		request.on_fail == nil and world.on_fail or request.on_fail, request.id, request.streaming,
		request.on_partial, request.ladder or ladder)
end

--- Lists one field of every request sent so far.
local function sent(world, field)
	local list = {}
	for index, call in ipairs(world.calls) do list[index] = call[field] end
	return list
end

--- Fails the newest request until no new one follows.
local function fail_all(world)
	repeat
		local count = #world.calls
		world.calls[count].fail()
	until #world.calls == count
end





-- ==============================
-- ==============================
-- ======= 1/ Sequence ==========
-- ==============================
-- ==============================

helpers.describe("MLX sequential requests", function()
	for _, strategy in ipairs({ "fetch_sequential", "fetch_parallel" }) do
		helpers.it(strategy .. " asks for one prediction after the other", function()
			World.fetch(function(world, fetch)
				dispatch(world, fetch, { strategy = strategy, count = 2, tokens = "8" })
				helpers.assert_eq(#world.calls, 1)
				local call = world.calls[1]
				helpers.assert_eq({ call.transport, call.model, call.system, call.full, call.tail, call.temperature,
					call.tokens, call.count, call.batch },
					{ "plain", "m", "prompt of p for 1", "full", "tail", 0.1, 8, 1, false })
				helpers.assert_nil(call.partial)
				world.now = 101.2345
				call.succeed({ A, B })
				helpers.assert_eq({ #world.calls, world.calls[2].temperature }, { 2, 0.2 })
				helpers.assert_eq({ #world.successes, world.successes[1].n, world.successes[1][2], world.successes[1][3] },
					{ 1, 3, 1234, false })
				helpers.assert_eq(#world.successes[1][1], 1, "one request brings one prediction")
				world.now = 102.2345
				world.calls[2].succeed({ B })
				helpers.assert_eq({ #world.calls, #world.successes, world.failures }, { 2, 3, 0 })
				helpers.assert_eq(world.successes[2], { n = 3, { A, B }, 2234, false })
				helpers.assert_eq(world.successes[3], { n = 3, { A, B }, 2234, true })
				helpers.assert_true(world.logged_exactly("info",
					"Résumé prédictions [sequential]: demandées=2, candidates=2, doublons=0, retenues=2"))
			end)
		end)
	end

	for _, case in ipairs({ { count = nil, sent = 1 }, { count = 0, sent = 1 }, { count = "2", sent = 2 },
		{ count = 2.9, sent = 2 }, { count = "many", sent = 1 } }) do
		helpers.it("sends " .. case.sent .. " for a requested count of " .. tostring(case.count), function()
			World.fetch(function(world, fetch)
				dispatch(world, fetch, { count = case.count })
				while #world.successes == 0 or world.successes[#world.successes][3] == false do
					world.calls[#world.calls].succeed({ A })
				end
				helpers.assert_eq(#world.calls, case.sent)
			end)
		end)
	end

	helpers.it("needs the temperature ladder", function()
		World.fetch(function(world, fetch)
			local ok, detail = pcall(function()
				fetch.fetch_sequential("full", "tail", "m", 0.4, 8, 1, PROFILE, world.on_success, world.on_fail)
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "test_mlx_fetch_sequential.lua")
			helpers.assert_contains(detail, "fetch_sequential needs the candidate temperature ladder")
			helpers.assert_eq({ #world.calls, world.failures }, { 0, 0 })
		end)
	end)

	helpers.it("tolerates a caller without callbacks", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch, { on_success = false, on_fail = false })
			world.calls[1].succeed({ A })
			dispatch(world, fetch, { on_success = false, on_fail = false })
			fail_all(world)
			helpers.assert_eq({ #world.calls, world.logged("error", "") }, { 3, 0 })
		end)
	end)

	helpers.it("ignores a repeated answer once it is complete", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch)
			world.calls[1].succeed({ A })
			world.calls[1].succeed({ B })
			helpers.assert_eq(world.successes[#world.successes][1], { A })
			helpers.assert_eq(#world.calls, 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Attempt Budget ========
-- ==================================
-- ==================================

helpers.describe("MLX sequential attempts", function()
	for name, answer in pairs({ ["no list"] = false, ["an empty list"] = {}, ["a scalar answer"] = { 5 } }) do
		helpers.it("asks another candidate after " .. name .. ", twice the count at most", function()
			World.fetch(function(world, fetch)
				dispatch(world, fetch, { count = 2 })
				for _ = 1, 4 do world.calls[#world.calls].succeed(answer) end
				helpers.assert_eq(sent(world, "temperature"), { 0.1, 0.2, 0.3, 0.4 })
				helpers.assert_eq({ #world.successes, world.failures, world.logged("info", "") }, { 0, 1, 0 })
			end)
		end)
	end

	helpers.it("retries a failure once, warmer and longer, within the budget", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch, { count = 2, ladder = function(index) return index end })
			fail_all(world)
			-- Candidate 3 is already warmer than the retry ceiling
			helpers.assert_eq(sent(world, "tokens"), { 8, 13, 8, 13 })
			helpers.assert_eq(sent(world, "temperature"), { 1, 1.18, 3, 1.3 })
			helpers.assert_eq({ world.failures, #world.successes }, { 1, 0 })
			helpers.assert_true(world.logged_exactly("debug", "[m] Variant 1/4 quick chat retry: tokens=13 temp=1.18"))
			helpers.assert_true(world.logged_exactly("debug", "[m] Variant 3/4 quick chat retry: tokens=13 temp=1.30"))
		end)
	end)

	helpers.it("retries from the shared temperature when the candidate has none", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch, { ladder = function() return nil end })
			world.calls[1].fail()
			helpers.assert_eq(world.calls[2].temperature, require("ai.engine.api.common").DEFAULT_TEMPERATURE + 0.18)
		end)
	end)

	helpers.it("does not retry past the budget", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch)
			world.calls[1].succeed({})
			world.calls[2].fail()
			helpers.assert_eq({ #world.calls, world.failures }, { 2, 1 })
		end)
	end)

	helpers.it("delivers what it has when the budget runs out", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch, { count = 2 })
			world.calls[1].succeed({ A })
			fail_all(world)
			helpers.assert_eq({ #world.calls, world.failures }, { 4, 0 })
			helpers.assert_eq(sent(world, "temperature"), { 0.1, 0.2, 0.2 + 0.18, 0.4 })
			helpers.assert_eq(world.successes[#world.successes], { n = 3, { A }, 0, true })
		end)
	end)
end)

helpers.describe("MLX sequential retry policy", function()
	for _, case in ipairs({
		{ name = "no multiplier", policy = { nil, 0.18, 5 }, sent = 1 },
		{ name = "a multiplier of 1", policy = { 1, 0.18, 5 }, sent = 1 },
		{ name = "a multiplier of 1.5", policy = { 1.5, 0.18, 5 }, sent = 1 },
		{ name = "a multiplier of 3", policy = { 3, 0.18, 5 }, sent = 3 },
	}) do
		helpers.it("sends " .. case.sent .. " failing request(s) with " .. case.name, function()
			World.fetch(function(world, fetch)
				dispatch(world, fetch)
				fail_all(world)
				helpers.assert_eq({ #world.calls, world.failures }, { case.sent, 1 })
			end, { retry_policy = case.policy })
		end)
	end

	helpers.it("follows the retry step and room of the policy", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch)
			world.calls[1].fail()
			helpers.assert_eq({ world.calls[2].tokens, world.calls[2].temperature }, { 28, 0.6 })
		end, { retry_policy = { 2, 0.5, 20 } })
	end)

	for _, dedup in ipairs({ true, false }) do
		helpers.it("counts a repeated text, deduplication = " .. tostring(dedup), function()
			World.fetch(function(world, fetch)
				dispatch(world, fetch, { count = 2 })
				world.calls[1].succeed({ A })
				world.calls[2].succeed({ { to_type = " a" } })
				helpers.assert_eq(#world.calls, dedup and 3 or 2)
				if dedup then world.calls[3].succeed({ { to_type = " b" } }) end
				local requested = "[sequential]: demandées=2, "
				helpers.assert_eq(world.logged("info", requested .. (dedup
					and "candidates=3, doublons=1, retenues=2" or "candidates=2, doublons=0, retenues=2")), 1)
				-- Each request tallies for itself: a shared table counted every answer twice.
				helpers.assert_true(not rawequal(world.calls[1].stats, world.calls[2].stats))
			end, { dedup = dedup })
		end)
	end
end)





-- ============================
-- ============================
-- ======= 3/ Stops ===========
-- ============================
-- ============================

helpers.describe("MLX sequence that stops early", function()
	helpers.it("never retries a refused credential", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch, { count = 2 })
			world.calls[1].fail(REFUSED)
			helpers.assert_eq({ #world.calls, world.failures }, { 1, 1 })
			helpers.assert_true(world.logged_exactly("warn",
				"[m] Variant 1/4 stopped: the credential was refused (no retry)."))
			dispatch(world, fetch, { count = 2 })
			world.calls[2].succeed({ A })
			world.calls[3].fail(REFUSED)
			helpers.assert_eq({ #world.calls, world.failures }, { 3, 1 })
			helpers.assert_eq(world.successes[#world.successes], { n = 3, { A }, 0, true })
		end)
	end)

	helpers.it("goes silent when the request changed before an answer", function()
		World.fetch(function(world, fetch)
			local id = 1
			local request = { count = 2, id = function() return id end }
			dispatch(world, fetch, request)
			world.calls[1].succeed({ A })
			id = 2
			world.calls[2].succeed({ B })
			world.calls[2].fail()
			world.calls[2].fail(REFUSED)
			helpers.assert_eq({ #world.calls, #world.successes, world.failures }, { 2, 1, 0 })
			helpers.assert_true(world.logged_exactly("debug",
				"Request batch cancelled: ID changed from 1 to 2 at step 3/4"))
		end)
	end)

	helpers.it("goes silent when the success callback changed the request", function()
		World.fetch(function(world, fetch)
			local id = 1
			dispatch(world, fetch, { count = 2, id = function() return id end, on_success = function() id = 2 end })
			world.calls[1].succeed({ A })
			helpers.assert_eq(#world.calls, 1)
		end)
	end)

	helpers.it("goes on for a request that had no identity when it left", function()
		World.fetch(function(world, fetch)
			local id = nil
			dispatch(world, fetch, { id = function() return id end })
			id = 2
			world.calls[1].succeed({ A })
			helpers.assert_eq(#world.successes, 2)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 4/ Streaming ==========
-- ===============================
-- ===============================

helpers.describe("MLX sequential streaming", function()
	helpers.it("streams each candidate under its own identity, never a retry", function()
		World.fetch(function(world, fetch)
			local painted = {}
			dispatch(world, fetch, { count = 2, streaming = true,
				on_partial = function(...) painted[#painted + 1] = table.pack(...) end })
			world.calls[1].partial("he")
			world.calls[1].partial("hello")
			world.calls[1].fail()
			world.calls[2].succeed({ A })
			world.calls[3].partial("bye")
			helpers.assert_eq(sent(world, "transport"), { "stream", "plain", "stream" })
			helpers.assert_nil(world.calls[2].partial)
			local texts, identities = {}, {}
			for index, entry in ipairs(painted) do texts[index], identities[index] = entry[1], entry[2] end
			helpers.assert_eq(texts, { "he", "hello", false, "bye" }, "a failed preview is withdrawn")
			helpers.assert_eq(type(identities[1]), "table")
			helpers.assert_true(rawequal(identities[1], identities[2]) and rawequal(identities[1], identities[3]))
			helpers.assert_true(not rawequal(identities[1], identities[4]))
		end)
	end)

	helpers.it("withdraws the preview of a changed request without asking again", function()
		World.fetch(function(world, fetch)
			local id, painted = 1, {}
			dispatch(world, fetch, { streaming = true, id = function() return id end,
				on_partial = function(text) painted[#painted + 1] = text end })
			id = 2
			world.calls[1].fail()
			helpers.assert_eq({ painted, #world.calls, world.failures }, { { false }, 1, 0 })
		end)
	end)

	helpers.it("returns what the reader answered", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch, { streaming = true, on_partial = function() return "kept" end })
			helpers.assert_eq(world.calls[1].partial("he"), "kept")
		end)
	end)

	helpers.it("streams without a reader", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch, { streaming = true })
			helpers.assert_eq(world.calls[1].transport, "stream")
			helpers.assert_nil(world.calls[1].partial)
			world.calls[1].fail()
			helpers.assert_eq(#world.calls, 2)
		end)
	end)

	helpers.it("never touches the reader without streaming", function()
		World.fetch(function(world, fetch)
			local painted = 0
			dispatch(world, fetch, { on_partial = function() painted = painted + 1 end })
			fail_all(world)
			helpers.assert_eq({ painted, #world.calls }, { 0, 2 })
		end)
	end)
end)
