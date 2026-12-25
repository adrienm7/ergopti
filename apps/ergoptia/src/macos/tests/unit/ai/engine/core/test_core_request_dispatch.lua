--- tests/unit/ai/engine/core/test_core_request_dispatch.lua

--- ==============================================================================
--- MODULE: LLM core, the requests it hands to a backend
--- DESCRIPTION:
--- Every argument of a prediction or of a single raw request must reach the
--- selected backend in its place: a swapped or dropped one changes what the
--- model is asked, or leaves a caller without its answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine_core_ports_fixture")
local entry, with_core = Fixture.entry, Fixture.with_core

--- Builds one named callback, so that a swap of two of them is visible.
local function callback(name) return function() return name end end
local on_success, on_fail, on_partial = callback("success"), callback("fail"), callback("partial")
local request_id, temperature_of, on_raw = callback("id"), callback("temperature"), callback("raw")

local PLAIN, BATCH = { id = "single-ask", system_single = "Do {n}" }, { id = "grouped-ask", batch = true, system_single = "Do {n}" }

--- Sends one prediction and returns the only call that reached a backend.
local function predict(core, world, count, sequential, profile)
	local before = #world.calls
	core.fetch_llm_prediction("full", "tail", "model", 0.3, 40, count, on_success, on_fail, sequential, false,
		request_id, on_partial, profile, temperature_of)
	helpers.assert_eq(#world.calls, before + 1)
	return world.calls[#world.calls]
end

--- Asserts the arguments of the only raw request, the options table aside.
local function assert_raw(world, backend, expected)
	helpers.assert_eq(#world.calls, 1)
	local call = world.calls[1]
	helpers.assert_eq(call.backend, backend)
	helpers.assert_eq(call.method, "request_raw")
	helpers.assert_eq(call.args.n, 9)
	for index, value in ipairs(expected) do
		helpers.assert_true(call.args[index] == value, "argument " .. index .. ": " .. tostring(call.args[index]))
	end
	return call.args[9]
end

helpers.describe("a prediction request", function()
	helpers.it("reaches the backend with every argument in its place", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("ollama"))
			for _, streaming in ipairs({ true, false }) do
				core.set_llm_streaming(streaming)
				for _, case in ipairs({
					{ method = "fetch_parallel", profile = PLAIN, sequential = false, tail = temperature_of },
					{ method = "fetch_sequential", profile = PLAIN, sequential = true, tail = temperature_of },
					{ method = "fetch_batch", profile = BATCH, sequential = false },
				}) do
					local call = predict(core, world, 3, case.sequential, case.profile)
					helpers.assert_eq(call.backend, "ollama")
					helpers.assert_eq(call.method, case.method)
					local expected = { "full", "tail", "model", 0.3, 40, 3, case.profile, on_success, on_fail,
						request_id, streaming, on_partial, case.tail }
					helpers.assert_eq(call.args.n, #expected)
					for index, value in ipairs(expected) do
						helpers.assert_true(call.args[index] == value, case.method .. " argument " .. index)
					end
				end
			end
		end)
	end)

	helpers.it("asks for a whole number of predictions, at least one", function()
		with_core({}, function(core, world)
			for _, case in ipairs({
				{ 2.9, 2 }, { "3", 3 }, { 1, 1 }, { 0, 1 }, { -4, 1 }, { "many", 1 },
			}) do
				helpers.assert_eq(predict(core, world, case[1], false, PLAIN).args[6], case[2], tostring(case[1]))
			end
			helpers.assert_eq(predict(core, world, nil, false, PLAIN).args[6], 1)
		end)
	end)

	helpers.it("makes one plain call for a single prediction of a batch profile", function()
		with_core({}, function(core, world)
			helpers.assert_eq(predict(core, world, 1, false, BATCH).method, "fetch_sequential")
			helpers.assert_eq(predict(core, world, 2, false, BATCH).method, "fetch_batch")
		end)
	end)

	helpers.it("runs sequentially only on an explicit true", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_eq(predict(core, world, 3, nil, PLAIN).method, "fetch_parallel")
			helpers.assert_eq(predict(core, world, 3, true, PLAIN).method, "fetch_sequential")
		end)
	end)
end)

helpers.describe("the backend and the profile of a prediction request", function()
	helpers.it("sends one candidate after another to a backend that serves one call at a time", function()
		with_core({}, function(core, world)
			world.set_remote({ entry("a", "keychain:a") }, "a")
			for _, backend in ipairs({ "mlx", "api" }) do
				helpers.assert_true(core.set_backend(backend))
				local call = predict(core, world, 3, false, PLAIN)
				helpers.assert_eq(call.backend, backend)
				helpers.assert_eq(call.method, "fetch_sequential")
			end
		end)
	end)

	helpers.it("runs the active profile unless another one is given for this request", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_user_profiles({ PLAIN, BATCH }))
			helpers.assert_true(core.set_active_profile("grouped-ask"))
			local call = predict(core, world, 3, false, nil)
			helpers.assert_eq(call.method, "fetch_batch")
			helpers.assert_eq(call.args[7].id, "grouped-ask")
			helpers.assert_eq(predict(core, world, 3, false, PLAIN).args[7].id, "single-ask")
			helpers.assert_eq(core.get_active_profile().id, "grouped-ask")
		end)
	end)

	helpers.it("refuses a profile that is not a profile table", function()
		with_core({}, function(core, world)
			local ok, err = pcall(core.fetch_llm_prediction, "full", "tail", "model", 0.3, 40, 1, on_success, on_fail,
				false, false, request_id, on_partial, "plain")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "the profile override must be a profile table, got string")
			helpers.assert_eq(#world.calls, 0)
		end)
	end)
end)

helpers.describe("a single raw request", function()
	helpers.it("runs a profile's own prompt, for one answer", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("mlx"))
			core.fetch_raw_completion(PLAIN, "full", "tail", "model", 0.3, 40, on_raw, on_fail)
			local options = assert_raw(world, "mlx", { "model", "Do 1", "full", "tail", 0.3, 40, on_raw, on_fail })
			helpers.assert_nil(options)
		end)
	end)

	helpers.it("passes on the authority of a profile request", function()
		with_core({}, function(core, world)
			local current = callback("current")
			core.fetch_raw_completion(PLAIN, "full", "tail", "model", 0.3, 40, on_raw, on_fail, current)
			local options = assert_raw(world, "ollama", { "model", "Do 1", "full", "tail", 0.3, 40, on_raw, on_fail })
			helpers.assert_true(options.current == current)
			helpers.assert_nil(options.chat, "a profile request keeps its PREFIX/TAIL turn")
		end)
	end)

	helpers.it("sends the caller's own prompt as a chat turn without a tail", function()
		with_core({}, function(core, world)
			local current = callback("current")
			core.fetch_raw_text("system", "user", "model", 0.3, 40, on_raw, on_fail, current)
			local options = assert_raw(world, "ollama", { "model", "system", "user", "", 0.3, 40, on_raw, on_fail })
			helpers.assert_eq(options.chat, true)
			helpers.assert_true(options.current == current)
		end)
	end)

	helpers.it("accepts an empty user turn and no authority", function()
		with_core({}, function(core, world)
			core.fetch_raw_text("system", "", "model", 0.3, 40, on_raw, on_fail)
			local options = assert_raw(world, "ollama", { "model", "system", "", "", 0.3, 40, on_raw, on_fail })
			helpers.assert_eq(options, { chat = true })
		end)
	end)
end)

helpers.describe("a raw request that cannot be sent", function()
	helpers.it("refuses incomplete requests before any backend is asked", function()
		with_core({}, function(core, world)
			for _, case in ipairs({
				{ "fetch_raw_completion", "the profile must be a profile table, got string", "plain", "full", "tail" },
				{ "fetch_raw_completion", "current must be a function or nil",
					PLAIN, "full", "tail", "model", 0.3, 40, on_raw, on_fail, true },
				{ "fetch_raw_text", "current must be a function or nil",
					"system", "user", "model", 0.3, 40, on_raw, on_fail, true },
				{ "fetch_raw_text", "a system prompt and a user text are required", "", "user" },
				{ "fetch_raw_text", "a system prompt and a user text are required", 5, "user" },
				{ "fetch_raw_text", "a system prompt and a user text are required", "system", 5 },
			}) do
				local ok, err = pcall(core[case[1]], table.unpack(case, 3, 11))
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, case[1] .. ": " .. case[2])
			end
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("names the backend that has no single request", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("mlx"))
			world.mlx.request_raw = nil
			for name, args in pairs({
				fetch_raw_completion = { PLAIN, "full", "tail" }, fetch_raw_text = { "system", "user" },
			}) do
				local ok, err = pcall(core[name], table.unpack(args))
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, name .. ": backend 'mlx' has no single request")
			end
		end)
	end)
end)

helpers.describe("the modifiers of an acceptance key", function()
	helpers.it("match only when exactly the expected ones are held", function()
		with_core({}, function(core)
			local names = { "cmd", "alt", "shift", "ctrl" }
			for expected = 0, 15 do
				local target = {}
				for bit, name in ipairs(names) do
					if expected & (1 << (bit - 1)) ~= 0 then target[#target + 1] = name end
				end
				for held = 0, 15 do
					local flags = {}
					for bit, name in ipairs(names) do
						if held & (1 << (bit - 1)) ~= 0 then flags[name] = true end
					end
					helpers.assert_eq(core.check_modifiers(flags, target), held == expected,
						table.concat(target, "+") .. " against mask " .. held)
				end
			end
		end)
	end)

	helpers.it("never match a disabled key, and skip a name the keyboard does not have", function()
		with_core({}, function(core)
			helpers.assert_eq(core.check_modifiers({}, { "none" }), false)
			helpers.assert_eq(core.check_modifiers({}, nil), false)
			helpers.assert_eq(core.check_modifiers({ cmd = true }, { "none", "cmd" }), true)
			helpers.assert_eq(core.check_modifiers({ cmd = true, fn = true }, { "cmd", "hyper" }), true)
		end)
	end)
end)
