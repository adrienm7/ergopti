--- tests/unit/ai/engine/core/test_core_warmup_dispatch.lua

--- ==============================================================================
--- MODULE: LLM core, warmup dispatch and backend status
--- DESCRIPTION:
--- A warmup reaches the selected backend with the model and the profile it is
--- for, and reports truthfully whether the backend took it. The status readers
--- answer for the selected backend only.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine_core_ports_fixture")
local entry, with_core = Fixture.entry, Fixture.with_core

--- Points the core at one backend; "api" also gets an active entry.
local function select_backend(core, world, backend)
	world.set_remote({ entry("a", "keychain:a", "remote-model") }, "a")
	helpers.assert_true(core.set_backend(backend))
end

helpers.describe("warming up a model", function()
	for _, backend in ipairs({ "ollama", "mlx", "api" }) do
		helpers.it("reaches " .. backend .. " only, with the model and the given profile", function()
			with_core({}, function(core, world)
				select_backend(core, world, backend)
				local profile = { id = "mine", system_single = "X" }
				helpers.assert_eq(core.warmup_model("some-model", profile), true)
				helpers.assert_eq(#world.warmups, 1)
				helpers.assert_eq(world.warmups[1].backend, backend)
				helpers.assert_eq(world.warmups[1].args[1], "some-model")
				helpers.assert_true(world.warmups[1].args[2] == profile)
				helpers.assert_eq(world.logged("debug",
					"dispatching to backend '" .. backend .. "' for model 'some-model'"), 1)
			end)
		end)
	end

	helpers.it("uses the active profile when none is given", function()
		with_core({}, function(core, world)
			local profile = { id = "mine", label = "Mine", system_single = "X" }
			helpers.assert_true(core.set_user_profiles({ profile }))
			helpers.assert_true(core.set_active_profile("mine"))
			helpers.assert_true(core.warmup_model("some-model"))
			helpers.assert_eq(world.warmups[1].args[2].id, "mine")
		end)
	end)

	helpers.it("hands back what the backend acquired", function()
		with_core({}, function(core, world)
			world.ollama.warmup = function() return true, "lease" end
			local accepted, acquired = core.warmup_model("some-model")
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(acquired, "lease")
		end)
	end)

	helpers.it("refuses a missing model name before asking any backend", function()
		with_core({}, function(core, world)
			for _, model in ipairs({ "", 5, false }) do
				helpers.assert_eq(core.warmup_model(model), false)
			end
			helpers.assert_eq(core.warmup_model(nil), false)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_eq(world.logged("debug", "model_name is empty"), 4)
		end)
	end)

	for _, case in ipairs({
		{ name = "raises", warmup = function() error("warmup exploded") end, detail = "warmup exploded" },
		{ name = "answers a truthy value that is not a commitment", warmup = function() return "soon" end,
			detail = "did not commit: soon" },
	}) do
		helpers.it("reports a refusal and warns when the backend " .. case.name, function()
			with_core({}, function(core, world)
				world.ollama.warmup = case.warmup
				helpers.assert_eq(core.warmup_model("some-model"), false)
				helpers.assert_eq(world.logged("warn", case.detail), 1)
			end)
		end)
	end
end)

helpers.describe("warming up a model around a pause", function()
	helpers.it("leaves the model cold during a pause, and dispatches under an owner that is not paused", function()
		with_core({}, function(core, world)
			local paused = true
			world.pause_owner({ is_paused = function() return paused end })
			helpers.assert_eq(core.warmup_model("some-model"), true)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_eq(world.logged("debug", "'some-model' stays cold until resume"), 1)
			paused = false
			helpers.assert_eq(core.warmup_model("some-model"), true)
			helpers.assert_eq(#world.warmups, 1)
		end)
	end)

	helpers.it("dispatches under a pause owner that cannot tell its state yet", function()
		with_core({}, function(core, world)
			world.pause_owner({})
			helpers.assert_eq(core.warmup_model("some-model"), true)
			helpers.assert_eq(#world.warmups, 1)
		end)
	end)
end)

helpers.describe("the status of the selected backend", function()
	helpers.it("is ready only on an exact confirmation of that backend", function()
		with_core({}, function(core, world)
			for _, backend in ipairs({ "ollama", "mlx", "api" }) do
				select_backend(core, world, backend)
				local port = backend == "api" and world.remote or world[backend]
				helpers.assert_eq(core.is_backend_ready(), false)
				port.is_ready = function() return true end
				helpers.assert_eq(core.is_backend_ready(), true)
				port.is_ready = function() return "loading" end
				helpers.assert_eq(core.is_backend_ready(), false)
			end
		end)
	end)

	helpers.it("does not hold back a backend that has no readiness probe", function()
		with_core({}, function(core, world)
			world.ollama.is_ready = nil
			helpers.assert_eq(core.is_backend_ready(), true)
		end)
	end)

	helpers.it("has failed to load only when the backend says so", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_eq(core.is_backend_load_failed(), false, "Ollama has no such verdict")
			helpers.assert_true(core.set_backend("mlx"))
			helpers.assert_eq(core.is_backend_load_failed(), false)
			world.mlx.is_load_failed = function() return true end
			helpers.assert_eq(core.is_backend_load_failed(), true)
			world.mlx.is_load_failed = function() return "maybe" end
			helpers.assert_eq(core.is_backend_load_failed(), false)
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_eq(core.is_backend_load_failed(), false, "another backend's failure is not this one's")
		end)
	end)

	helpers.it("judges models and availability with the selected backend", function()
		with_core({}, function(core, world)
			local function on_available() end
			local function on_missing() end
			for _, backend in ipairs({ "ollama", "mlx", "api" }) do
				select_backend(core, world, backend)
				helpers.assert_eq(core.is_thinking_model("qwen3"), backend .. " judged qwen3")
				core.check_availability("qwen3", on_available, on_missing)
				local call = world.calls[#world.calls]
				helpers.assert_eq(call.backend, backend)
				helpers.assert_eq(call.method, "check_availability")
				helpers.assert_eq(call.args.n, 3)
				helpers.assert_eq(call.args[1], "qwen3")
				helpers.assert_true(call.args[2] == on_available and call.args[3] == on_missing)
			end
			helpers.assert_eq(#world.calls, 3)
		end)
	end)
end)

helpers.describe("the streaming controls of the core", function()
	helpers.it("cancels the stream of the selected backend and reports a refusal", function()
		with_core({}, function(core, world)
			helpers.assert_true(core.set_backend("mlx"))
			helpers.assert_eq(core.cancel_streaming(), true)
			helpers.assert_eq(world.logged("error", "stream cancellation"), 0)
			world.mlx.cancel_streaming = function() return false end
			helpers.assert_eq(core.cancel_streaming(), false)
			helpers.assert_eq(world.logged("error",
				"Backend stream cancellation did not commit (result: false)."), 1)
			world.mlx.cancel_streaming = function() error("cancel exploded") end
			helpers.assert_eq(core.cancel_streaming(), false)
			helpers.assert_eq(world.logged("error", "cancel exploded"), 1)
		end)
	end)

	helpers.it("hands the inference client to the three backends", function()
		with_core({}, function(core, world)
			local client = { post = function() end, cancel = function() end }
			core.set_inference_client(client)
			local received = {}
			for _, call in ipairs(world.calls) do
				helpers.assert_eq(call.method, "set_inference_client")
				helpers.assert_true(call.args[1] == client)
				received[#received + 1] = call.backend
			end
			table.sort(received)
			helpers.assert_eq(received, { "api", "mlx", "ollama" })
		end)
	end)

	helpers.it("streams only on an explicit true and says which way it went", function()
		with_core({}, function(core, world)
			core.set_llm_streaming(true)
			helpers.assert_eq(core.streaming_snapshot().streaming, true)
			helpers.assert_eq(world.logged("debug", "Streaming: on."), 1)
			local generation = core.streaming_snapshot().generation
			core.set_llm_streaming(true)
			helpers.assert_eq(core.streaming_snapshot().generation, generation, "an unchanged switch retires nothing")
			core.set_llm_streaming("yes")
			helpers.assert_eq(core.streaming_snapshot().generation, generation + 1)
			helpers.assert_eq(core.streaming_snapshot().streaming, false)
			helpers.assert_eq(world.logged("debug", "Streaming: off."), 1)
		end)
	end)
end)

helpers.describe("the profile registry of the core", function()
	helpers.it("finds a profile by its exact id, user profiles included, without selecting it", function()
		with_core({}, function(core)
			helpers.assert_true(core.set_user_profiles({ { id = "mine", label = "Mine", system_single = "X" } }))
			helpers.assert_true(core.set_active_profile("basic"))
			helpers.assert_eq(core.find_profile("mine").label, "Mine")
			helpers.assert_eq(core.find_profile("basic").id, "basic")
			helpers.assert_nil(core.find_profile("deleted"))
			helpers.assert_eq(core.get_active_profile().id, "basic")
		end)
	end)

	helpers.it("lists the user profiles in order, in a list of the caller's own", function()
		with_core({}, function(core)
			local first, second = { id = "one", system_single = "1" }, { id = "two", system_single = "2" }
			helpers.assert_true(core.set_user_profiles({ first, second }))
			local listed = core.get_user_profiles()
			helpers.assert_eq(#listed, 2)
			helpers.assert_true(listed[1] == first and listed[2] == second)
			listed[1] = nil
			helpers.assert_eq(#core.get_user_profiles(), 2, "emptying the answer leaves the registry whole")
		end)
	end)

	helpers.it("names the entry it refuses", function()
		with_core({}, function(core, world)
			helpers.assert_eq(core.set_user_profiles("garbage"), false)
			helpers.assert_eq(world.logged("error", "profiles_table must be a table"), 1)
			helpers.assert_eq(core.set_user_profiles({ { id = "one" }, "two" }), false)
			helpers.assert_eq(world.logged("error", "entry 2 must be a table, got string."), 1)
			helpers.assert_eq(core.set_user_profiles({ { id = 0 / 0 } }), false)
			helpers.assert_eq(world.logged("error", "entry 1 has a NaN profile id."), 1)
			helpers.assert_eq(core.get_user_profiles(), {})
			helpers.assert_eq(core.set_user_profiles({ { id = 7 }, { id = "eight" } }), true)
			helpers.assert_eq(world.logged("debug", "User profiles: 2 custom profile(s)."), 1)
			helpers.assert_eq(#core.get_user_profiles(), 2)
		end)
	end)
end)
