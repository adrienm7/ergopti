--- tests/unit/ai/engine/mlx/inference/test_mlx_fetch_batch.lua

--- ==============================================================================
--- MODULE: MLX dispatcher — one request for several predictions
--- DESCRIPTION:
--- Pins what the batch strategy asks the request engine, how it hands the answer
--- over with and without streaming, and that a changed request identity drops it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

local PROFILE = { id = "p", batch = "batch-flag" }
local A, B = { to_type = " a" }, { to_type = " b" }

--- Dispatches one batch; `request` overrides the defaults.
--- @param world table
--- @param fetch table
--- @param request table|nil
--- @return table call What the request engine received.
local function dispatch(world, fetch, request)
	request = request or {}
	fetch.fetch_batch("full", "tail", "m", request.temperature or 0.4, request.tokens or 8, request.count or 3,
		PROFILE, request.on_success == nil and world.on_success or request.on_success,
		request.on_fail == nil and world.on_fail or request.on_fail, request.id, request.streaming, world.on_partial)
	return world.calls[#world.calls]
end





-- ==============================
-- ==============================
-- ======= 1/ Injection =========
-- ==============================
-- ==============================

helpers.describe("MLX dispatcher initialisation", function()
	for name, ctx in pairs({
		["no context"] = false,
		["no plain request"] = { post_and_parse_streaming = function() end },
		["no streamed request"] = { post_and_parse = function() end },
	}) do
		helpers.it("fails every strategy with " .. name, function()
			World.fetch(function(world, fetch)
				fetch.init(ctx)
				local refused = world.logged_exactly("error",
					"ApiMlxFetch.init(): ctx must be a table — module non-functional.")
				helpers.assert_eq(refused, ctx == false)
				local ladder = function() return 0.1 end
				for index, strategy in ipairs({ "fetch_batch", "fetch_parallel", "fetch_sequential" }) do
					fetch[strategy]("full", "tail", "m", 0.4, 8, 3, PROFILE, world.on_success, world.on_fail,
						nil, false, nil, ladder)
					helpers.assert_eq({ world.failures, #world.calls }, { index, 0 })
					-- A caller without a failure callback is tolerated
					fetch[strategy]("full", "tail", "m", 0.4, 8, 3, PROFILE, nil, nil, nil, false, nil, ladder)
				end
				helpers.assert_eq(world.logged("error",
					"'fetch_batch' called before ApiMlxFetch.init() — request mechanics not injected."), 2)
				helpers.assert_eq(world.logged("error",
					"'fetch_sequential' called before ApiMlxFetch.init() — request mechanics not injected."), 4)
			end, { uninitialised = true })
		end)
	end

	for _, case in ipairs({ { flag = "yes", dedup = "true" }, { dedup = "false" } }) do
		helpers.it("announces its deduplication, " .. case.dedup, function()
			World.fetch(function(world, fetch)
				fetch.init({ post_and_parse = world.plain, post_and_parse_streaming = world.streamed,
					dedup_enabled = case.flag })
				helpers.assert_eq(world.lines, { { level = "debug", channel = World.CHANNEL,
					text = "ApiMlxFetch initialized (dedup=" .. case.dedup .. ")." } })
			end, { uninitialised = true })
		end)
	end
end)





-- =============================
-- =============================
-- ======= 2/ Request ==========
-- =============================
-- =============================

helpers.describe("MLX batch request", function()
	helpers.it("asks once for every prediction", function()
		World.fetch(function(world, fetch)
			local call = dispatch(world, fetch)
			helpers.assert_eq(#world.calls, 1)
			helpers.assert_eq({ call.transport, call.model, call.system, call.full, call.tail, call.temperature,
				call.tokens, call.count, call.batch },
				{ "plain", "m", "prompt of p for 3", "full", "tail", 0.4, 39, 3, "batch-flag" })
			helpers.assert_eq(call.stats, { candidates = 0, duplicates = 0, kept = 0 })
			helpers.assert_nil(call.partial, "a plain request never paints partial text")
			call.fail()
			helpers.assert_eq({ world.failures, #world.calls }, { 1, 1 })
		end)
	end)

	helpers.it("reads numbers given as text and falls back to the shared temperature", function()
		World.fetch(function(world, fetch)
			local call = dispatch(world, fetch, { temperature = "unset", tokens = "8", count = 1 })
			helpers.assert_eq(call.temperature, require("ai.engine.api.common").DEFAULT_TEMPERATURE)
			helpers.assert_eq(call.tokens, 8)
		end)
	end)

	helpers.it("streams through the streaming request with the caller's reader", function()
		World.fetch(function(world, fetch)
			local call = dispatch(world, fetch, { streaming = true })
			helpers.assert_eq(call.transport, "stream")
			helpers.assert_true(rawequal(call.partial, world.on_partial))
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 3/ Delivery =========
-- =============================
-- =============================

helpers.describe("MLX batch delivery", function()
	for _, case in ipairs({
		{ name = "one streamed answer", streaming = true, results = { A } },
		{ name = "several streamed answers", streaming = true, results = { A, B } },
		{ name = "one plain answer", streaming = false, results = { A } },
	}) do
		helpers.it("hands over " .. case.name .. " at once", function()
			World.fetch(function(world, fetch)
				local call = dispatch(world, fetch, { streaming = case.streaming })
				world.now = 101.2345
				call.stats.candidates, call.stats.duplicates = 5, 2
				call.succeed(case.results)
				helpers.assert_eq(world.successes, { { n = 3, case.results, 1234, true } })
				helpers.assert_true(world.logged_exactly("info", "Résumé prédictions [batch]: demandées=3, "
					.. "candidates=5, doublons=2, retenues=" .. #case.results))
			end)
		end)
	end

	helpers.it("reveals several plain answers one by one", function()
		World.fetch(function(world, fetch)
			local call = dispatch(world, fetch)
			world.now = 101.2345
			call.succeed({ A, B })
			helpers.assert_eq(world.successes, { { n = 4, { A }, 1234, false, true } })
			world.fire(world.timers[1])
			helpers.assert_eq(world.successes[2], { n = 4, { A, B }, 1234, true, false })
		end)
	end)

	helpers.it("stops the reveal once the request changed", function()
		World.fetch(function(world, fetch)
			local id = 1
			dispatch(world, fetch, { id = function() return id end }).succeed({ A, B })
			id = 2
			world.fire(world.timers[1])
			helpers.assert_eq(#world.successes, 1)
		end)
	end)

	helpers.it("drops the answer of a changed request", function()
		World.fetch(function(world, fetch)
			local id = 1
			local call = dispatch(world, fetch, { id = function() return id end })
			id = 2
			call.succeed({ A })
			helpers.assert_eq({ #world.successes, world.logged("info", "") }, { 0, 0 })
			id = 1
			call.succeed({ A })
			helpers.assert_eq(#world.successes, 1)
		end)
	end)

	helpers.it("delivers a request that had no identity when it left", function()
		World.fetch(function(world, fetch)
			local id = nil
			local call = dispatch(world, fetch, { id = function() return id end })
			id = 2
			call.succeed({ A })
			helpers.assert_eq(#world.successes, 1)
		end)
	end)

	helpers.it("tolerates a caller without a success callback", function()
		World.fetch(function(world, fetch)
			dispatch(world, fetch, { on_success = false }).succeed({ A })
			helpers.assert_eq({ world.logged("info", "retenues=1"), world.logged("error", "") }, { 1, 0 })
		end)
	end)
end)
