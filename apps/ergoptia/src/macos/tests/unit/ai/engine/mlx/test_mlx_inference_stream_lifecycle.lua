--- tests/unit/ai/engine/mlx/test_mlx_inference_stream_lifecycle.lua

--- ==============================================================================
--- MODULE: MLX request engine — start, exit and leftovers of a stream
--- DESCRIPTION:
--- Pins what a stream waits for before it starts, what its curl's exit releases
--- and delivers, and who removes the payload file on every path.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

local HELLO = World.event({ content = "hello" }) .. World.DONE





-- ==============================
-- ==============================
-- ======= 1/ Admission =========
-- ==============================
-- ==============================

helpers.describe("MLX stream admission", function()
	helpers.it("takes the next generation without a teardown when nothing runs", function()
		World.inference(function(world)
			world.stream().exit(15, "", "")
			world.stream()
			helpers.assert_eq({ world.ctx.stream.generation, world.cancel_calls }, { 2, 0 })
		end)
	end)

	for _, owned in ipairs({ "task", "timeout" }) do
		helpers.it("tears the previous stream down while its " .. owned .. " is owned", function()
			World.inference(function(world)
				world.ctx.stream[owned] = {}
				world.stream()
				helpers.assert_eq({ world.cancel_calls, #world.tasks, world.failures }, { 1, 1, 0 })
			end)
		end)

		for _, answer in ipairs({ false, "pending" }) do
			helpers.it("refuses to overlap a " .. owned .. " whose teardown answers " .. tostring(answer), function()
				World.inference(function(world)
					local previous = {}
					world.ctx.stream[owned] = previous
					world.ctx.cancel_streaming = function() return answer end
					world.stream()
					helpers.assert_eq({ #world.tasks, world.failures, world.ctx.stream.generation }, { 0, 1, 0 })
					helpers.assert_true(rawequal(world.ctx.stream[owned], previous))
					helpers.assert_true(world.logged_exactly("error",
						"Cannot start MLX stream while the previous task remains owned."))
				end)
			end)
		end
	end

	helpers.it("waits until an earlier payload is really removed", function()
		World.inference(function(world)
			world.refuse_removal = true
			local first = world.stream()
			first.exit(15, "", "")
			helpers.assert_not_nil(World.read_file(first.path))
			world.stream()
			helpers.assert_eq({ #world.tasks, world.failures, world.ctx.stream.generation }, { 1, 1, 1 })
			helpers.assert_true(world.logged_exactly("error",
				"Cannot start MLX stream while earlier payload cleanup remains owned."))
			world.refuse_removal = false
			world.stream()
			helpers.assert_eq({ #world.tasks, world.failures }, { 2, 1 })
			helpers.assert_nil(World.read_file(first.path))
		end)
	end)

	helpers.it("starts with no chunk seen", function()
		World.inference(function(world)
			world.ctx.stream.has_chunks = true
			local task = world.stream()
			helpers.assert_eq(world.ctx.stream.has_chunks, false)
			helpers.assert_true(rawequal(world.ctx.stream.task, task))
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #1 STREAM task started (payload: " .. task.path .. ")."))
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Failed Start ========
-- ================================
-- ================================

helpers.describe("MLX stream whose curl does not start", function()
	for _, outcome in ipairs({ "throw", "nil", "scalar", "no_start" }) do
		helpers.it("fails and leaves nothing behind after a spawn answering " .. outcome, function()
			World.inference(function(world)
				world.spawn_outcomes = { outcome }
				world.stream()
				helpers.assert_eq({ world.failures, #world.timers }, { 1, 0 })
				helpers.assert_nil(world.ctx.stream.task)
				helpers.assert_nil(World.read_file(world.paths[1]))
				helpers.assert_eq(world.logged("error",
					"[short-name] #1 STREAM task creation did not commit (result: "), 1)
			end)
		end)
	end

	for _, outcome in ipairs({ "false", "nil", "throw" }) do
		helpers.it("stops the curl after a start answering " .. outcome, function()
			World.inference(function(world)
				world.start_outcomes = { outcome }
				world.terminate_outcomes = { "settle" }
				local task = world.stream()
				helpers.assert_eq({ task.terminations, world.failures, #world.timers }, { 1, 1, 0 })
				helpers.assert_nil(world.ctx.stream.task)
				helpers.assert_nil(World.read_file(task.path))
				helpers.assert_eq(world.logged("error",
					"[short-name] #1 STREAM task start did not commit (result: "), 1)
			end)
		end)
	end

	helpers.it("removes the payload itself when the exit could not be observed", function()
		World.inference(function(world)
			world.start_outcomes = { "false" }
			world.observe_outcomes = { "false" }
			world.terminate_outcomes = { "settle" }
			local task = world.stream()
			helpers.assert_eq(world.failures, 1)
			helpers.assert_nil(World.read_file(task.path))
		end)
	end)

	helpers.it("reports only after the exit of a curl that refused to start", function()
		World.inference(function(world)
			world.start_outcomes = { "false" }
			local task = world.stream()
			helpers.assert_eq({ task.terminations, world.failures }, { 1, 0 })
			helpers.assert_not_nil(World.read_file(task.path))
			task.exit(15, "", "")
			helpers.assert_eq(world.failures, 1)
			helpers.assert_nil(World.read_file(task.path))
		end)
	end)

	helpers.it("tolerates a caller without callbacks", function()
		World.inference(function(world)
			local silent = { on_success = false, on_fail = false, on_partial = false }
			world.spawn_outcomes = { "throw" }
			world.stream(silent)
			world.start_outcomes = { "false" }
			world.stream(silent).exit(15, "", "")
			for _, exit in ipairs({ { 28, "" }, { 0, "" }, { 0, World.DONE }, { 0, HELLO }, { 0, "data: {\n\n" } }) do
				world.stream(silent).exit(exit[1], exit[2], "")
			end
			helpers.assert_eq(world.logged("error", "raised"), 0)
			helpers.assert_eq(#world.metrics, 1)
		end)
	end)
end)





-- ========================
-- ========================
-- ======= 3/ Exit ========
-- ========================
-- ========================

helpers.describe("MLX stream exit", function()
	helpers.it("releases everything and delivers one list, once", function()
		World.inference(function(world)
			local stream = world.ctx.stream
			local task = world.stream()
			task.chunk(HELLO)
			local deadline = world.timer(World.IDLE_DEADLINE)
			local at_delivery
			world.on_success = function(...)
				at_delivery = { stream.task == nil, stream.timeout == nil, stream.has_chunks, World.read_file(task.path) == nil }
				world.successes[#world.successes + 1] = table.pack(...)
			end
			-- The request captured the recorder above only from the next stream on
			task.exit(0, "", "")
			helpers.assert_eq({ #world.successes, world.successes[1].n, world.failures }, { 1, 1, 0 })
			helpers.assert_true(rawequal(world.cancels[#world.cancels], deadline.handle))
			helpers.assert_nil(deadline.handle.timer)

			task = world.stream()
			task.chunk(HELLO)
			task.exit(0, "", "")
			helpers.assert_eq(at_delivery, { true, true, false, true })
			helpers.assert_eq(world.typed(), { " hello", " hello" })
		end)
	end)

	helpers.it("stays silent after an explicit stop", function()
		World.inference(function(world)
			local task = world.stream()
			task.chunk(HELLO)
			task.exit(15, "", "")
			helpers.assert_eq({ #world.successes, world.failures, world.logged("error", "") }, { 0, 0, 0 })
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #1 STREAM: terminated mid-flight — no callbacks."))
			helpers.assert_nil(world.ctx.stream.timeout)
			helpers.assert_nil(World.read_file(task.path))
		end)
	end)

	for _, code in ipairs({ 1, 14, 16, 28 }) do
		helpers.it("discards a complete text after exit " .. code, function()
			World.inference(function(world)
				local task = world.stream()
				task.chunk(HELLO)
				task.exit(code, "", ("e"):rep(300))
				helpers.assert_eq({ #world.successes, world.failures }, { 0, 1 })
				helpers.assert_true(world.logged_exactly("error", "[short-name] #1 STREAM transport failed (exit="
					.. code .. ") — discarding partial output."))
				helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 STREAM on_done: exit=" .. code
					.. " remaining_len=0 stderr='" .. ("e"):rep(200) .. "'"))
			end)
		end)
	end

	helpers.it("leaves a successor's state alone", function()
		World.inference(function(world)
			local stream = world.ctx.stream
			local task = world.stream()
			task.chunk(HELLO)
			local successor, deadline = {}, {}
			stream.generation, stream.task, stream.timeout = 7, successor, deadline
			local cancels = #world.cancels
			helpers.assert_eq(task.chunk(HELLO), false)
			helpers.assert_eq(#world.partials, 1)
			task.exit(0, "", "")
			helpers.assert_eq({ #world.successes, world.failures, #world.cancels, stream.has_chunks }, { 0, 0, cancels, true })
			helpers.assert_true(rawequal(stream.task, successor) and rawequal(stream.timeout, deadline))
			helpers.assert_nil(World.read_file(task.path), "its own payload is still its own to remove")
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #1 STREAM: superseded by newer request (gen 1 vs 7) — no callbacks."))
		end)
	end)

	helpers.it("keeps a curl of its own generation that is not its own", function()
		World.inference(function(world)
			local task = world.stream()
			local other = {}
			world.ctx.stream.task, world.ctx.stream.has_chunks = other, true
			task.exit(15, "", "")
			helpers.assert_true(rawequal(world.ctx.stream.task, other))
			helpers.assert_eq(world.ctx.stream.has_chunks, true)
		end)
	end)

	helpers.it("keeps its curl published for a successor generation to retire", function()
		World.inference(function(world)
			local task = world.stream()
			world.ctx.stream.generation = 7
			task.exit(15, "", "")
			helpers.assert_true(rawequal(world.ctx.stream.task, task))
		end)
	end)

	for _, outcome in ipairs({ "false", "throw" }) do
		helpers.it("delivers but keeps a deadline whose cancellation answers " .. outcome, function()
			World.inference(function(world)
				local task = world.stream()
				task.chunk(HELLO)
				world.cancel_outcomes = { outcome }
				task.exit(0, "", "")
				helpers.assert_eq(#world.successes, 1)
				helpers.assert_true(rawequal(world.ctx.stream.timeout, world.timer(World.IDLE_DEADLINE).handle))
				helpers.assert_eq(world.logged("error",
					"[short-name] #1 STREAM completion watchdog cancellation did not commit (result: "), 1)
			end)
		end)
	end

	helpers.it("arms no timer for a curl that ended while starting", function()
		World.inference(function(world)
			world.on_start = function(task) task.exit(0, HELLO, "") end
			local task = world.stream()
			helpers.assert_eq({ world.typed(), #world.timers, task.terminations }, { { " hello" }, 0, 0 })
			helpers.assert_nil(world.ctx.stream.task)
			helpers.assert_eq(world.logged("debug", "STREAM task started"), 0)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Payload File ========
-- ================================
-- ================================

helpers.describe("MLX stream payload fallback", function()
	helpers.it("outlives curl's own limit and spares a running curl", function()
		World.inference(function(world)
			local task = world.stream()
			helpers.assert_eq(#world.timers_of(World.CLEANUP_DEADLINE), 1)
			world.fire(world.timer(World.CLEANUP_DEADLINE))
			helpers.assert_not_nil(World.read_file(task.path))
		end)
	end)

	helpers.it("removes the file of a curl whose exit was never delivered", function()
		World.inference(function(world)
			local task = world.stream()
			task.isSettled = function() return true end
			world.fire(world.timer(World.CLEANUP_DEADLINE))
			helpers.assert_nil(World.read_file(task.path))
			helpers.assert_eq(world.removals, 1)
		end)
	end)

	for _, outcome in ipairs({ "refuse", "throw" }) do
		helpers.it("streams on when its timer answers " .. outcome, function()
			World.inference(function(world)
				world.after_outcomes = { outcome }
				local task = world.stream()
				helpers.assert_eq(world.logged("error",
					"[short-name] #1 STREAM payload cleanup timer did not commit (result: "), 1)
				helpers.assert_eq(#world.timers_of(World.IDLE_DEADLINE), 1)
				task.chunk(HELLO)
				task.exit(0, "", "")
				helpers.assert_eq(world.typed(), { " hello" })
			end)
		end)
	end
end)





-- ===============================
-- ===============================
-- ======= 5/ Predictions ========
-- ===============================
-- ===============================

helpers.describe("MLX stream predictions", function()
	--- Streams one whole answer and returns the typed texts and the counters.
	local function predictions(world, request, text)
		request.stats = {}
		world.stream(request).exit(0, World.event({ content = text }) .. World.DONE, "")
		return world.typed(), request.stats
	end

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
			helpers.assert_eq({ typed, stats }, { { " one" }, { candidates = 1, kept = 1 } })
		end)
	end)

	helpers.it("splits a batch, skips an unusable block and drops a repeated one", function()
		World.inference(function(world)
			local typed, stats = predictions(world, { batch = true, count = 3 }, "one===http://x===one===two")
			helpers.assert_eq({ typed, stats }, { { " one", " two" }, { candidates = 3, kept = 2, duplicates = 1 } })
			helpers.assert_true(world.logged_exactly("debug", "[short-name] #1 STREAM: 2 result(s)."))
		end)
	end)

	helpers.it("stops at the requested count", function()
		World.inference(function(world)
			local typed, stats = predictions(world, { batch = true, count = 2 }, "one===two===three")
			helpers.assert_eq({ typed, stats.candidates }, { { " one", " two" }, 2 })
		end)
	end)

	for _, batch in ipairs({ false, true }) do
		helpers.it("fails when nothing can be typed, batch = " .. tostring(batch), function()
			World.inference(function(world)
				local typed, stats = predictions(world, { batch = batch }, "http://example.org")
				helpers.assert_eq({ typed, stats, world.failures, #world.metrics, #world.successes }, { {}, {}, 1, 0, 0 })
			end)
		end)
	end

	helpers.it("logs the duration and the first 250 bytes", function()
		World.inference(function(world)
			local task = world.stream()
			world.now = 101.2345
			task.exit(0, World.event({ content = ("x"):rep(300) }) .. World.DONE, "")
			helpers.assert_true(world.logged_exactly("debug",
				"[short-name] #1 STREAM_DONE (1234ms) -> " .. ("x"):rep(250)))
		end)
	end)

	helpers.it("records the parsed answer with the whole prompt", function()
		World.inference(function(world)
			predictions(world, { model = "m", system = "Go {n} REWRITE:", full = "jd", tail = "jd" }, "REWRITE: jeudi")
			local entry = world.metrics[1]
			helpers.assert_eq({ #world.metrics, entry.n, entry[1], entry[3] }, { 1, 4, "jd", nil })
			helpers.assert_true(rawequal(entry[2], world.successes[1][1]))
			helpers.assert_eq(entry[4], { backend = "mlx", model = "m", system_prompt = "Go {n} REWRITE:",
				user_prompt = "Go 1 REWRITE:\n\njd" })
		end)
	end)
end)
