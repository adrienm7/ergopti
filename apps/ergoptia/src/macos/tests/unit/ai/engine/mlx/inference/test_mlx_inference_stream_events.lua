--- tests/unit/ai/engine/mlx/inference/test_mlx_inference_stream_events.lua

--- ==============================================================================
--- MODULE: MLX request engine — reading the events of a stream
--- DESCRIPTION:
--- Pins the text each server-sent event adds, how hidden reasoning is wrapped,
--- which bytes are framing, and what a stream abandoned by its server reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

--- Streams the given bytes in one chunk and ends the curl cleanly.
--- @param world table
--- @param bytes string
--- @param request table|nil
local function deliver(world, bytes, request)
	local task = world.stream(request)
	task.chunk(bytes)
	task.exit(0, "", "")
end





-- ============================
-- ============================
-- ======= 1/ Tokens ==========
-- ============================
-- ============================

helpers.describe("MLX stream tokens", function()
	for _, case in ipairs({
		{ name = "content", events = { { content = "he" }, { content = "llo" } },
			partials = { "he", "hello" }, typed = { " hello" } },
		{ name = "reasoning before its answer",
			events = { { reasoning_content = "a" }, { reasoning_content = "b" }, { content = "hi" }, { content = "!" } },
			partials = { "<think>a", "<think>ab", "<think>ab</think>hi", "<think>ab</think>hi!" }, typed = { " hi!" } },
		{ name = "reasoning under its other name", events = { { reasoning = "a" }, { content = "hi" } },
			partials = { "<think>a", "<think>a</think>hi" }, typed = { " hi" } },
		{ name = "one reasoning when both names are present",
			events = { { reasoning_content = "a", reasoning = "b" }, { content = "hi" } },
			partials = { "<think>a", "<think>a</think>hi" }, typed = { " hi" } },
		{ name = "the second name when the first is empty",
			events = { { reasoning_content = "", reasoning = "b" }, { content = "hi" } },
			partials = { "<think>b", "<think>b</think>hi" }, typed = { " hi" } },
		{ name = "reasoning and content of one event", events = { { reasoning = "a", content = "hi" } },
			partials = { "<think>a</think>hi" }, typed = { " hi" } },
		{ name = "reasoning resumed after content",
			events = { { reasoning = "a" }, { content = "hi" }, { reasoning = "b" }, { content = "!" } },
			partials = { "<think>a", "<think>a</think>hi", "<think>a</think>hi<think>b", "<think>a</think>hi<think>b</think>!" },
			typed = { " hi!" } },
		{ name = "nothing from empty or foreign fields",
			events = { { role = "assistant" }, { content = "" }, { reasoning = "" }, { content = 5 }, { reasoning = 5 },
				{ reasoning_content = 5 }, { content = "hi" } },
			partials = { "hi" }, typed = { " hi" } },
	}) do
		helpers.it("accumulates " .. case.name, function()
			World.inference(function(world)
				local bytes = ""
				for _, delta in ipairs(case.events) do bytes = bytes .. World.event(delta) end
				deliver(world, bytes .. World.DONE)
				helpers.assert_eq(world.partials, case.partials)
				helpers.assert_eq(world.typed(), case.typed)
				helpers.assert_eq(world.failures, 0)
			end)
		end)
	end

	helpers.it("reads the text of the completions endpoint, unless a delta is present", function()
		World.inference(function(world)
			local bytes = ""
			for _, choice in ipairs({ { text = "he" }, { text = "" }, { text = 5 }, { text = "no", delta = { role = "a" } },
				{ text = "llo" } }) do
				bytes = bytes .. "data: " .. World.body(choice) .. "\n\n"
			end
			deliver(world, bytes .. World.DONE)
			helpers.assert_eq(world.partials, { "he", "hello" })
			helpers.assert_eq(world.typed(), { " hello" })
		end)
	end)

	helpers.it("never types reasoning that no answer followed", function()
		World.inference(function(world)
			deliver(world, World.event({ reasoning = "secret plan" }) .. World.DONE)
			helpers.assert_eq({ #world.successes, world.failures }, { 0, 1 })
			helpers.assert_eq(world.logged("debug", "[short-name] #1 STREAM: parse yielded 0 result(s)."), 1)
		end)
	end)

	helpers.it("works without a partial reader and contains a raising one", function()
		World.inference(function(world)
			deliver(world, World.event({ content = "hello" }) .. World.DONE, { on_partial = false })
			helpers.assert_eq(world.logged("error", ""), 0)
			deliver(world, World.event({ content = "hello" }) .. World.DONE,
				{ on_partial = function() error("PAINT") end })
			helpers.assert_eq(world.typed(), { " hello", " hello" })
			local common_errors = 0
			for _, line in ipairs(world.lines) do
				if line.level == "error" and line.text:find("on_partial raised: ", 1, true) then
					common_errors = common_errors + 1
				end
			end
			helpers.assert_eq(common_errors, 1)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Framing =========
-- ============================
-- ============================

helpers.describe("MLX stream framing", function()
	for _, case in ipairs({
		{ name = "ignores an event of another field", bytes = 'event: {"error":"x"}\ndatum: {"error":"x"}\n\n' },
		{ name = "ignores a comment holding data", bytes = ':data: {"error":"x"}\n\n' },
		{ name = "ignores an empty data field", bytes = "data:\n\n" },
		{ name = "ignores a data field without a colon", bytes = "data\n\n" },
		{ name = "ignores a field name without a colon", bytes = "retry\n\n" },
		{ name = "ignores repeated blank lines", bytes = "\n\n\r\n" },
	}) do
		helpers.it(case.name, function()
			World.inference(function(world)
				deliver(world, case.bytes .. World.event({ content = "hello" }) .. World.DONE)
				helpers.assert_eq({ world.typed(), world.failures }, { { " hello" }, 0 })
			end)
		end)
	end

	helpers.it("joins an empty data line to its event", function()
		World.inference(function(world)
			deliver(world, World.event({ content = "hello" }) .. "data\ndata: [DONE]\n\n")
			helpers.assert_eq({ #world.successes, world.failures }, { 0, 1 }, "the event is no bare completion marker")
		end)
	end)

	helpers.it("removes one space after the colon, not two", function()
		World.inference(function(world)
			deliver(world, World.event({ content = "hello" }) .. "data:[DONE]\n\n")
			helpers.assert_eq(#world.successes, 1)
			deliver(world, World.event({ content = "hello" }) .. "data:  [DONE]\n\n")
			helpers.assert_eq({ #world.successes, world.failures }, { 1, 1 })
		end)
	end)

	helpers.it("assembles an event cut at every byte", function()
		World.inference(function(world)
			local task = world.stream()
			for byte in (World.event({ content = "hello" }) .. World.DONE):gmatch(".") do
				helpers.assert_eq(task.chunk(byte), true)
			end
			task.exit(0, "", "")
			helpers.assert_eq({ world.typed(), world.partials }, { { " hello" }, { "hello" } })
		end)
	end)

	helpers.it("reads the bytes left at the exit after the pending ones", function()
		World.inference(function(world)
			local task = world.stream()
			local bytes = World.event({ content = "hello" }) .. World.DONE
			task.chunk(bytes:sub(1, 20))
			task.exit(0, bytes:sub(21), "")
			helpers.assert_eq(world.typed(), { " hello" })
		end)
	end)

	helpers.it("logs the first 120 bytes of each chunk and line", function()
		World.inference(function(world)
			world.stream().chunk(":" .. ("x"):rep(200) .. "\r\n")
			local start = ":" .. ("x"):rep(119)
			helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 STREAM chunk (203 bytes): '" .. start .. "'"))
			helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 SSE line: '" .. start .. "'"))
			world.tasks[1].chunk("id: 7\r\n")
			helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 SSE line: 'id: 7'"))
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Abandoned Streams ========
-- =====================================
-- =====================================

helpers.describe("MLX stream abandoned by its server", function()
	local HELLO = World.event({ content = "hello" })

	for name, event in pairs({
		["an error"] = 'data: {"error":{"message":"x"},"choices":[{"delta":{"content":"lost"}}]}\n\n',
		["malformed JSON"] = "data: {broken\n\n",
		["a scalar"] = "data: 5\n\n",
		["no choices"] = "data: {}\n\n",
		["an object of choices"] = 'data: {"choices":{}}\n\n',
		["a null choice"] = 'data: {"choices":[null]}\n\n',
		["a scalar choice"] = 'data: {"choices":["x"]}\n\n',
	}) do
		helpers.it("fails after " .. name .. " and shows no later text", function()
			World.inference(function(world)
				deliver(world, HELLO .. event .. World.event({ content = "more" }) .. World.DONE)
				helpers.assert_eq({ world.partials, #world.successes, world.failures }, { { "hello" }, 0, 1 })
				helpers.assert_true(world.logged_exactly("warn",
					"[short-name] #1 STREAM provider or protocol failure — discarding partial output."))
			end)
		end)
	end

	for name, case in pairs({
		["malformed JSON"] = { event = "data: {broken\n\n", text = "process_sse_payload: JSON parse failed — rejecting stream." },
		["a scalar"] = { event = "data: 5\n\n", text = "[short-name] #1 SSE decode fail: type_obj=number" },
		["an answer without choices"] = { event = "data: {}\n\n", text = "[short-name] #1 SSE decode fail: type_obj=table" },
	}) do
		helpers.it("names " .. name .. " in the log", function()
			World.inference(function(world)
				world.stream().chunk(case.event)
				helpers.assert_true(world.logged_exactly("debug", case.text))
			end)
		end)
	end
end)

helpers.describe("MLX stream that ends incomplete", function()
	local HELLO = World.event({ content = "hello" })

	helpers.it("fails when a chunk is lost, not when one is empty", function()
		World.inference(function(world)
			local task = world.stream()
			helpers.assert_eq(task.chunk(""), true)
			helpers.assert_eq({ world.ctx.stream.has_chunks, #world.timers_of(World.IDLE_DEADLINE) }, { false, 1 })
			task.chunk(HELLO .. World.DONE)
			task.exit(0, "", "")
			helpers.assert_eq({ #world.successes, world.failures }, { 1, 0 })

			task = world.stream()
			helpers.assert_eq(task.chunk(nil), true)
			helpers.assert_eq(#world.timers_of(World.IDLE_DEADLINE), 3)
			task.chunk(HELLO .. World.DONE)
			task.exit(0, "", "")
			helpers.assert_eq({ #world.successes, world.failures }, { 1, 1 })
		end)
	end)

	helpers.it("fails when the last bytes are lost", function()
		World.inference(function(world)
			local task = world.stream()
			task.chunk(HELLO .. World.DONE)
			task.exit(0, nil, nil)
			helpers.assert_eq({ #world.successes, world.failures }, { 0, 1 })
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #1 STREAM on_done: exit=0 remaining_len=-1 stderr=''"))
		end)
	end)

	helpers.it("fails without the completion marker", function()
		World.inference(function(world)
			deliver(world, HELLO)
			helpers.assert_eq({ #world.successes, world.failures }, { 0, 1 })
			helpers.assert_true(world.logged_exactly("warn",
				"[short-name] #1 STREAM ended without its completion marker — discarding partial output."))
		end)
	end)

	helpers.it("fails when the server completed without any text", function()
		World.inference(function(world)
			deliver(world, World.DONE)
			helpers.assert_eq({ #world.successes, world.failures }, { 0, 1 })
			helpers.assert_true(world.logged_exactly("warn", "[short-name] #1 STREAM: empty accumulation — on_fail."))
		end)
	end)

	helpers.it("accepts a usage event without a choice", function()
		World.inference(function(world)
			deliver(world, HELLO .. 'data: {"choices":[],"usage":{"total_tokens":3}}\n\n' .. World.DONE)
			helpers.assert_eq({ world.typed(), world.failures }, { { " hello" }, 0 })
		end)
	end)
end)
