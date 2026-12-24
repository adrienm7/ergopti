--- tests/unit/ai/engine/mlx/server/test_mlx_request_wiring.lua

--- ==============================================================================
--- MODULE: MLX controller — availability, delegation and stream cancellation
--- DESCRIPTION:
--- Pins what the controller hands to its request engine and dispatcher, the
--- availability verdict, and how the shared stream state is retired.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")





-- ===============================
-- ===============================
-- ======= 1/ Availability =======
-- ===============================
-- ===============================

--- Answers one availability check and returns what the callbacks received.
local function check(status)
	local received = {}
	World.run(nil, function(world, api)
		api.check_availability("m", function(...) received = { "available", select("#", ...) } end,
			function(...) received = { "missing", select("#", ...), ... } end)
		helpers.assert_eq(#world.requests, 1)
		local request = world.check_client.requests[1]
		helpers.assert_eq({ request.method, request.url, request.headers },
			{ "GET", World.BASE_URL .. "/v1/models", {} })
		helpers.assert_eq(world.logged("debug", "Checking MLX server availability"), 1)
		request.answer(status)
		local available = status == 200
		helpers.assert_eq(world.logged("info", "MLX server is available."), available and 1 or 0)
		helpers.assert_eq(world.logged("warn", "MLX server is missing or unreachable."), available and 0 or 1)
	end)
	return received
end

helpers.describe("MLX server availability", function()
	helpers.it("is available only on a 200", function()
		helpers.assert_eq(check(200), { "available", 0 })
		helpers.assert_eq(check(404), { "missing", 1, false })
		helpers.assert_eq(check(0), { "missing", 1, false })
	end)

	helpers.it("contains a raising callback and tolerates none", function()
		World.run(nil, function(world, api)
			for _, status in ipairs({ 200, 500 }) do
				api.check_availability("m", function() error("A") end, function() error("B") end)
				world.check_client.requests[#world.check_client.requests].answer(status)
				api.check_availability("m")
				world.check_client.requests[#world.check_client.requests].answer(status)
			end
			helpers.assert_eq(world.logged("info", "is available"), 2)
			helpers.assert_eq(world.logged("warn", "missing or unreachable"), 2)
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Delegation =======
-- =============================
-- =============================

helpers.describe("MLX request delegation, part 1", function()
	helpers.it("feeds the request engine with the live discovery getters", function()
		World.run(nil, function(world, api, discovery)
			local ctx = world.inference.ctx
			discovery.set_base_url("http://127.0.0.1:4000")
			discovery.set_model_hf_path("org/model")
			world.publish_model("/models/local")
			helpers.assert_eq(ctx.completions_endpoint(), "http://127.0.0.1:4000/v1/completions")
			helpers.assert_eq(ctx.chat_endpoint(), "http://127.0.0.1:4000/v1/chat/completions")
			helpers.assert_eq(ctx.model_hf_path(), "org/model")
			helpers.assert_eq(ctx.read_active_model_arg(), "/models/local")
			helpers.assert_eq(ctx.server_model_id, discovery.get_server_model_id)
			helpers.assert_eq(ctx.cancel_streaming, api.cancel_streaming)
			helpers.assert_eq(ctx.stream, { generation = 0, has_chunks = false })
			local engine = require("ai.engine.api.mlx_inference")
			helpers.assert_eq(world.fetch.ctx, {
				post_and_parse = engine.post_and_parse,
				post_and_parse_streaming = engine.post_and_parse_streaming,
				dedup_enabled = "dedup-policy",
			})
		end)
	end)

	for _, name in ipairs({ "fetch_batch", "fetch_parallel", "fetch_sequential" }) do
		helpers.it("forwards every argument and result of " .. name, function()
			World.run(nil, function(world, api)
				helpers.assert_eq({ api[name]("a", nil, "c", nil) }, { name .. "-result", "second" })
				local call = world.fetch.calls[1]
				helpers.assert_eq(call.name, name)
				helpers.assert_eq(call.args.n, 4)
				helpers.assert_eq({ call.args[1], call.args[3] }, { "a", "c" })
			end)
		end)
	end

	helpers.it("hands the HTTP client over", function()
		World.run(nil, function(world, api)
			local client = {}
			helpers.assert_eq(api.set_inference_client(client), "set_inference_client-result")
			helpers.assert_true(world.inference.calls[1].args[1] == client)
		end)
	end)

	helpers.it("sends one raw, unparsed and non-deduplicated request", function()
		World.run(nil, function(world, api)
			local on_raw, on_fail = function() end, function() end
			helpers.assert_eq(api.request_raw("m", "sys", "full", "tail", 0.3, 40, on_raw, on_fail, { chat = true }),
				"post_and_parse-result")
			local call = world.inference.calls[1]
			helpers.assert_eq(call.name, "post_and_parse")
			helpers.assert_eq({ table.unpack(call.args, 1, 8) }, { "m", "sys", "full", "tail", 0.3, 40, 1, false })
			helpers.assert_nil(call.args[9])
			helpers.assert_eq({ call.args[10] == on_fail, call.args[13] == on_raw }, { true, true })
			helpers.assert_eq(call.args[11], { candidates = 0, duplicates = 0, kept = 0 })
			helpers.assert_eq({ call.args[12], call.args[14], call.args.n }, { false, true, 14 })
		end)
	end)

	helpers.it("forces the chat route only for an explicit true", function()
		World.run(nil, function(world, api)
			for _, options in ipairs({ false, "chat", {}, { chat = "yes" } }) do
				api.request_raw("m", "", "f", "t", 0, 1, function() end, nil, options)
				helpers.assert_eq(world.inference.calls[#world.inference.calls].args[14], false)
			end
		end)
	end)
end)

helpers.describe("MLX request delegation, part 2", function()
	helpers.it("refuses a raw request without a receiver", function()
		World.run(nil, function(world, api)
			local ok, detail = pcall(api.request_raw, "m", "", "f", "t", 0, 1, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "api_mlx.request_raw: on_raw must be a function")
			helpers.assert_eq(#world.inference.calls, 0)
		end)
	end)

	helpers.it("records the Hugging Face path in discovery", function()
		World.run(nil, function(_, api, discovery)
			api.set_model_hf_path("org/model")
			helpers.assert_eq(discovery.get_model_hf_path(), "org/model")
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 3/ Stream Cancellation =======
-- ======================================
-- ======================================

--- Puts one curl handle in the stream state the engine shares.
local function stream_task(world, mode)
	local task = { settled = false }
	function task.isSettled() return task.settled end
	function task.onSettled(observer) task.observer = observer; return true end
	function task.terminate()
		if mode == "refuse" then return false, "refused" end
		if mode == "settle" then
			task.settled = true
			task.observer()
			return true, "settled"
		end
		return true, "pending"
	end
	world.inference.ctx.stream.task = task
	return task
end

helpers.describe("MLX stream cancellation", function()
	helpers.it("retires the callbacks of the superseded stream even when idle", function()
		World.run(nil, function(world, api)
			helpers.assert_eq(api.cancel_streaming(), true)
			helpers.assert_eq(api.cancel_streaming(), true)
			helpers.assert_eq(world.inference.ctx.stream.generation, 2)
			helpers.assert_eq(world.cancel_calls, 0)
		end)
	end)

	for mode, phase in pairs({ prefill = false, ["mid-flight"] = true }) do
		helpers.it("releases a settled curl in its " .. mode .. " phase", function()
			World.run(nil, function(world, api)
				stream_task(world, "settle")
				world.inference.ctx.stream.has_chunks = phase
				helpers.assert_eq(api.cancel_streaming(), true)
				helpers.assert_nil(world.inference.ctx.stream.task)
				helpers.assert_eq(world.logged("debug", "Active MLX stream terminated (" .. mode .. ")."), 1)
			end)
		end)
	end

	helpers.it("retains a curl whose exit is pending, without an error", function()
		World.run(nil, function(world, api)
			local task = stream_task(world, "pending")
			helpers.assert_eq(api.cancel_streaming(), false)
			helpers.assert_true(world.inference.ctx.stream.task == task)
			helpers.assert_eq(world.logged("debug", "awaiting native exit"), 1)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("retains a curl whose termination is refused, with an error", function()
		World.run(nil, function(world, api)
			local task = stream_task(world, "refuse")
			helpers.assert_eq(api.cancel_streaming(), false)
			helpers.assert_true(world.inference.ctx.stream.task == task)
			helpers.assert_eq(world.logged("error", "Active MLX stream termination failed; retained for retry: refused"), 1)
		end)
	end)

	for _, outcome in ipairs({ "false", "nil", "throw" }) do
		helpers.it("retains the stream timeout when its cancellation answers " .. outcome, function()
			World.run(nil, function(world, api)
				local stream = world.inference.ctx.stream
				stream.timeout = require("core.events.timer_scheduler").after(9, function() end)
				world.cancel_outcomes = { outcome }
				helpers.assert_eq(api.cancel_streaming(), false)
				helpers.assert_eq(#world.live(9), 1)
				helpers.assert_eq(stream.generation, 1)
				helpers.assert_eq(world.logged("error", "MLX stream timeout cancellation failed"), 1)
				helpers.assert_eq(api.cancel_streaming(), true)
				helpers.assert_nil(stream.timeout)
				helpers.assert_eq(#world.live(9), 0)
			end)
		end)
	end
end)
