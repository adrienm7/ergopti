--- tests/unit/ai/engine/mlx/test_mlx_inference_response.lua

--- ==============================================================================
--- MODULE: MLX request engine — reading the answer of a plain POST
--- DESCRIPTION:
--- Pins which answers become predictions, where their text is taken from, and
--- what the caller, the deduplication counters and the metrics receive.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")





-- =============================
-- =============================
-- ======= 1/ Refusals =========
-- =============================
-- =============================

helpers.describe("MLX answer refusal", function()
	for _, status in ipairs({ 0, 199, 201, 404, 500 }) do
		helpers.it("fails on HTTP " .. status .. " even with a usable body", function()
			World.inference(function(world)
				world.post().answer(status, World.body({ text = "hello" }))
				helpers.assert_eq({ world.failures, #world.successes }, { 1, 0 })
				helpers.assert_true(world.logged_exactly("error", "MLX HTTP " .. status .. " (response body withheld)."))
				helpers.assert_nil(world.timers[1].handle.timer, "the answered request keeps no deadline")
			end)
		end)
	end

	for name, body in pairs({
		["malformed JSON"] = "{broken", ["a scalar"] = "5", ["no choices"] = "{}",
		["scalar choices"] = '{"choices":1}', ["empty choices"] = '{"choices":[]}',
		["a scalar choice"] = '{"choices":["hello"]}',
		["an error beside an answer"] = '{"error":"x","choices":[{"text":"hello"}]}',
		["a false error"] = '{"error":false,"choices":[{"text":"hello"}]}',
	}) do
		helpers.it("fails on " .. name, function()
			World.inference(function(world)
				world.post().answer(200, body)
				helpers.assert_eq({ world.failures, #world.successes }, { 1, 0 })
				helpers.assert_true(world.logged_exactly("debug",
					"[short-name] #1 Unusable response (error/decode/choices)."))
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "no text", choice = { index = 0 } },
		{ name = "an empty text", choice = { text = "" } },
		{ name = "a numeric text", choice = { text = 5 } },
		{ name = "an empty message beside a text", choice = { message = { content = "" }, text = "hello" } },
		{ name = "reasoning only", choice = { message = { reasoning = "hmm" } }, reasoning = 1 },
		{ name = "empty reasoning", choice = { message = { reasoning = "" } } },
		{ name = "numeric reasoning", choice = { message = { reasoning = 5 } } },
	}) do
		helpers.it("fails on " .. case.name, function()
			World.inference(function(world)
				world.post().answer(200, World.body(case.choice))
				helpers.assert_eq({ world.failures, #world.successes }, { 1, 0 })
				helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 Empty content in choices[1]"))
				helpers.assert_eq(world.logged("debug", "[short-name] #1 Reasoning-only response detected (empty content)."),
					case.reasoning or 0)
			end)
		end)
	end

	for _, batch in ipairs({ false, true }) do
		helpers.it("fails when nothing can be typed, batch = " .. tostring(batch), function()
			World.inference(function(world)
				local stats = {}
				world.post({ batch = batch, stats = stats }).answer(200, World.body({ text = "http://example.org" }))
				helpers.assert_eq({ world.failures, #world.successes, #world.metrics }, { 1, 0, 0 })
				helpers.assert_eq(stats, {})
				helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 PARSED -> 0 result (parser failure)"))
			end)
		end)
	end

	helpers.it("tolerates a caller without callbacks", function()
		World.inference(function(world)
			for _, answer in ipairs({ { 500, "" }, { 200, "{}" }, { 200, World.body({ text = "" }) },
				{ 200, World.body({ text = "http://x" }) }, { 200, World.body({ text = "hello" }) } }) do
				world.post({ on_success = false, on_fail = false }).answer(answer[1], answer[2])
			end
			helpers.assert_eq(world.logged("error", "raised"), 0)
			helpers.assert_eq(#world.metrics, 1)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Answer Text =========
-- ================================
-- ================================

helpers.describe("MLX answer text", function()
	for _, case in ipairs({
		{ name = "the completion text", choice = { text = "hello" }, text = "hello" },
		{ name = "the message", choice = { message = { content = "hello" }, text = "other" }, text = "hello" },
		{ name = "the parts of a message in order",
			choice = { message = { content = { { text = "he" }, 5, { text = 5 }, "ll", { type = "image" }, { text = "o" } } } },
			text = "hello" },
		{ name = "the only part of a message", choice = { message = { content = { { text = "hello" } } } }, text = "hello" },
		{ name = "the completion text beside parts without text",
			choice = { message = { content = { { type = "image" } } }, text = "hello" }, text = "hello" },
		{ name = "the answer after its reasoning", choice = { text = "<think>hmm</think> hello" }, text = "hello" },
	}) do
		helpers.it("reads " .. case.name, function()
			World.inference(function(world)
				world.post({ on_raw = world.on_raw }).answer(200, World.body(case.choice))
				helpers.assert_eq(world.raws, { { n = 1, case.text } })
				helpers.assert_eq({ #world.successes, world.failures, #world.metrics }, { 0, 0, 0 },
					"a raw reader replaces the parsed answer")
				world.post().answer(200, World.body(case.choice))
				helpers.assert_eq(world.typed(), { " " .. case.text })
				helpers.assert_eq({ #world.raws, world.failures }, { 1, 0 })
			end)
		end)
	end

	helpers.it("logs the duration and the first 250 bytes", function()
		World.inference(function(world)
			local request = world.post()
			world.now = 101.2345
			request.answer(200, World.body({ text = ("x"):rep(300) }))
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #1 RAW (1234ms, 300 chars) -> " .. ("x"):rep(250)))
			helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 PARSED -> 1 result(s)"))
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Predictions =========
-- ================================
-- ================================

helpers.describe("MLX predictions of one answer", function()
	--- Answers one request and returns the typed texts and the counters.
	local function predictions(world, request, text)
		request.stats = {}
		world.post(request).answer(200, World.body({ message = { content = text } }))
		return world.typed(), request.stats
	end

	helpers.it("spaces the text against the context", function()
		World.inference(function(world)
			helpers.assert_eq(predictions(world, { full = "typed " }, "hello"), { "hello" })
		end)
	end)

	helpers.it("corrects against the tail it was given", function()
		World.inference(function(world)
			helpers.assert_eq(predictions(world, { system = "REWRITE:", full = "Hi. jd", tail = "jd" },
				"REWRITE: jeudi"), { "jeudi" })
			helpers.assert_eq(world.successes[1][1][1].deletes, 2)
		end)
	end)

	helpers.it("keeps one prediction of a separated answer that is not a batch", function()
		World.inference(function(world)
			local typed, stats = predictions(world, { count = 3 }, "one\n===\ntwo")
			helpers.assert_eq(typed, { " one" })
			helpers.assert_eq(stats, { candidates = 1, kept = 1 })
		end)
	end)

	helpers.it("splits a batch, skips an unusable block and drops a repeated one", function()
		World.inference(function(world)
			local typed, stats = predictions(world, { batch = true, count = 3 }, "one===http://x===one===two")
			helpers.assert_eq(typed, { " one", " two" })
			helpers.assert_eq(stats, { candidates = 3, kept = 2, duplicates = 1 })
			helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 PARSED -> 2 result(s)"))
		end)
	end)

	helpers.it("stops at the requested count", function()
		World.inference(function(world)
			local typed, stats = predictions(world, { batch = true, count = 2 }, "one===two===three")
			helpers.assert_eq(typed, { " one", " two" })
			helpers.assert_eq(stats.candidates, 2)
		end)
	end)

	helpers.it("delivers one list and nothing else, once", function()
		World.inference(function(world)
			local request = world.post()
			request.answer(200, World.body({ text = "hello" }))
			request.answer(200, World.body({ text = "again" }))
			request.answer(500, "")
			helpers.assert_eq({ #world.successes, world.successes[1].n, world.failures }, { 1, 1, 0 })
		end)
	end)

	helpers.it("records the parsed answer in the metrics", function()
		World.inference(function(world)
			world.post({ model = "m", system = "Go {n} REWRITE:", full = "jd", tail = "jd" })
				.answer(200, World.body({ message = { content = "REWRITE: jeudi" } }))
			local entry = world.metrics[1]
			helpers.assert_eq({ #world.metrics, entry.n, entry[1], entry[3] }, { 1, 4, "jd", nil })
			helpers.assert_true(rawequal(entry[2], world.successes[1][1]))
			helpers.assert_eq(entry[4],
				{ backend = "mlx", model = "m", system_prompt = "Go {n} REWRITE:", user_prompt = "jd" })
		end)
	end)

	for _, case in ipairs({
		{ name = "raising", engine = { log_llm = function() error("METRICS") end } },
		{ name = "partial", engine = {} },
		{ name = "missing", engine = false },
	}) do
		helpers.it("delivers with a " .. case.name .. " metrics engine", function()
			local previous = package.preload["metrics.engine"]
			if case.engine == false then
				package.preload["metrics.engine"] = function() error("NO METRICS") end
			end
			local ok, detail = xpcall(function()
				World.inference(function(world)
					world.post().answer(200, World.body({ text = "hello" }))
					world.stream().chunk(World.event({ content = "hello" }) .. World.DONE)
					world.tasks[1].exit(0, "", "")
					helpers.assert_eq(world.typed(), { " hello", " hello" })
				end, { prepare = function(world) world.metrics_engine = case.engine end })
			end, debug.traceback)
			package.preload["metrics.engine"] = previous
			if not ok then error(detail, 0) end
		end)
	end
end)
