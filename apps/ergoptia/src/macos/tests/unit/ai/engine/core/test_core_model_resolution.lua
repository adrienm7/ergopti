--- tests/unit/ai/engine/core/test_core_model_resolution.lua

--- ==============================================================================
--- MODULE: LLM core, the model a request names
--- DESCRIPTION:
--- A catalogue label becomes the identifier of the selected backend, read once
--- from the shared catalogue; anything else is sent as the user typed it. The
--- request settings hold exactly what the selected backend is asked with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine_core_ports_fixture")
local entry, with_core = Fixture.entry, Fixture.with_core

local CATALOGUE = [==[[
	{ "name": "provider without families" },
	{ "families": [ { "name": "family without models" }, { "models": [
		"not a model", { "urls": { "ollama": "https://o.invalid/library/nameless" } }, { "name": 5 },
		{ "name": "both", "urls": {
			"ollama": "https://o.invalid/library/both:2b", "mlx": "https://h.invalid/org/both-4bit" } },
		{ "name": "ollama-only", "urls": { "ollama": "https://o.invalid/library/only:1b", "mlx": "" } },
		{ "name": "mlx-only", "urls": { "mlx": "https://h.invalid/org/only-8bit" } },
		{ "name": "unpublished" }, { "name": "", "urls": { "ollama": "https://o.invalid/library/blank:1b" } }
	] } ] },
	{ "families": [ { "models": [ { "name": "last", "urls": { "ollama": "https://o.invalid/library/last:7b" } } ] } ] }
]]==]

--- Runs a case with the shared catalogue replaced by a file holding the given text.
local function with_catalogue(text, body)
	local path = os.tmpname()
	local file = assert(io.open(path, "w"))
	assert(file:write(text))
	assert(file:close())
	local ok, err = pcall(with_core, {}, function(core, world)
		world.paths.shared_llm_path = function(name)
			helpers.assert_eq(name, "models.json")
			return path
		end
		body(core, path)
	end)
	os.remove(path)
	if not ok then error(err, 0) end
end

--- The identifier one backend is sent for a label.
local function resolved(core, backend, label)
	helpers.assert_true(core.set_backend(backend))
	helpers.assert_true(core["set_llm_model_" .. backend](label))
	return core.get_current_model()
end

helpers.describe("the model identifier of the selected backend", function()
	helpers.it("comes from the catalogue entry of the label", function()
		with_catalogue(CATALOGUE, function(core)
			helpers.assert_eq(resolved(core, "ollama", "both"), "both:2b")
			helpers.assert_eq(resolved(core, "mlx", "both"), "both-4bit")
			helpers.assert_eq(resolved(core, "ollama", "ollama-only"), "only:1b")
			helpers.assert_eq(resolved(core, "mlx", "mlx-only"), "only-8bit")
			helpers.assert_eq(resolved(core, "ollama", "last"), "last:7b", "every provider is read")
		end)
	end)

	helpers.it("is the label itself when the catalogue has none for that backend", function()
		with_catalogue(CATALOGUE, function(core)
			helpers.assert_eq(resolved(core, "mlx", "ollama-only"), "ollama-only")
			helpers.assert_eq(resolved(core, "ollama", "mlx-only"), "mlx-only")
			helpers.assert_eq(resolved(core, "ollama", "unpublished"), "unpublished")
			helpers.assert_eq(resolved(core, "ollama", "typed/by-hand:1b"), "typed/by-hand:1b")
			helpers.assert_eq(resolved(core, "ollama", ""), "", "no model chosen stays no model")
		end)
	end)

	helpers.it("reads the catalogue once", function()
		with_catalogue(CATALOGUE, function(core, path)
			helpers.assert_eq(resolved(core, "ollama", "both"), "both:2b")
			assert(os.remove(path))
			helpers.assert_eq(resolved(core, "ollama", "last"), "last:7b", "typing never waits on the disk again")
		end)
	end)

	helpers.it("closes the catalogue it read", function()
		with_catalogue(CATALOGUE, function(core, path)
			local original, opened = io.open, nil
			io.open = function(name, ...)
				local handle, detail = original(name, ...)
				if name == path then opened = handle end
				return handle, detail
			end
			local ok, result = pcall(resolved, core, "ollama", "both")
			io.open = original
			helpers.assert_true(ok, tostring(result))
			helpers.assert_eq(io.type(opened), "closed file")
		end)
	end)

	helpers.it("is the label itself when the catalogue cannot be read", function()
		for _, text in ipairs({ "{ broken", "5", "" }) do
			with_catalogue(text, function(core)
				helpers.assert_eq(resolved(core, "ollama", "both"), "both")
			end)
		end
		for _, path in ipairs({ false, "/nonexistent/models.json" }) do
			with_core({}, function(core, world)
				world.paths.shared_llm_path = function() return path or nil end
				helpers.assert_eq(resolved(core, "ollama", "both"), "both")
			end)
		end
	end)

	helpers.it("is the model of the active API entry, as typed, or nothing", function()
		with_catalogue(CATALOGUE, function(core)
			local remote = core.api_remote
			helpers.assert_true(core.set_backend("api"))
			helpers.assert_eq(core.get_current_model(), "", "no entry, no model")
			remote.set_entries({ entry("a", "keychain:a", "both"), entry("b", "keychain:b", "") })
			remote.set_active_entry_id("a")
			helpers.assert_eq(core.get_current_model(), "both", "a provider's name is not a catalogue label")
			remote.set_active_entry_id("b")
			helpers.assert_eq(core.get_current_model(), "")
			remote.get_active_entry().model = 5
			helpers.assert_eq(core.get_current_model(), "")
		end)
	end)
end)

helpers.describe("choosing the model of a local backend", function()
	helpers.it("refuses a value that is not a name and keeps the model", function()
		with_core({}, function(core, world)
			for _, backend in ipairs({ "ollama", "mlx" }) do
				helpers.assert_eq(core["set_llm_model_" .. backend]("kept"), true)
				helpers.assert_eq(core["set_llm_model_" .. backend](5), false)
				helpers.assert_eq(core["set_llm_model_" .. backend](nil), false)
				helpers.assert_eq(core.configuration_snapshot()["llm_model_" .. backend], "kept")
			end
			helpers.assert_eq(world.resets, 1, "only an accepted Ollama model clears its readiness")
		end)
	end)

	helpers.it("reports a readiness reset that raises", function()
		with_core({}, function(core, world)
			world.ollama.reset_ready = function() error("reset exploded") end
			helpers.assert_eq(core.set_llm_model_ollama("new"), false)
			helpers.assert_eq(world.logged("error", "Ollama readiness reset raised during model transition: "), 1)
			helpers.assert_eq(world.logged("error", "reset exploded"), 1)
		end)
	end)

	helpers.it("refuses a choice replaced and restored during the readiness reset", function()
		with_core({}, function(core, world)
			local original = world.ollama.reset_ready
			world.ollama.reset_ready = function()
				world.ollama.reset_ready = original
				helpers.assert_true(core.set_llm_model_ollama("other"))
				helpers.assert_true(core.set_llm_model_ollama("mine"))
			end
			helpers.assert_eq(core.set_llm_model_ollama("mine"), false)
			helpers.assert_eq(core.configuration_snapshot().llm_model_ollama, "mine")
			helpers.assert_eq(world.logged("debug", "stale 'mine' result refused."), 1)
		end)
	end)

	helpers.it("keeps a pending warmup on the same model and refuses a new one it cannot stop", function()
		for _, case in ipairs({
			{ backend = "ollama", reason = "Ollama model replacement" },
			{ backend = "mlx", reason = "MLX model replacement" },
		}) do
			with_core({}, function(core, world)
				local setter = core["set_llm_model_" .. case.backend]
				helpers.assert_true(core.set_backend(case.backend))
				helpers.assert_true(setter("old"))
				helpers.assert_true(core.set_runtime_llm_enabled(true))
				helpers.assert_true(core.set_active_profile("advanced"))
				helpers.assert_true(setter("old"))
				helpers.assert_eq(#world.cancels, 0)

				world.cancel_refusals = 1
				helpers.assert_eq(setter("new"), false)
				helpers.assert_eq(core.get_current_model(), "old")
				helpers.assert_eq(world.logged("error", "cancellation for " .. case.reason .. " remains unsettled"), 1)
				helpers.assert_eq(world.logged("error", "set_llm_model_" .. case.backend
					.. ": deferred profile warmup cleanup remains owned."), 1)
				helpers.assert_true(setter("old"), "the same model retries the debt")
				helpers.assert_eq(#world.cancels, 2)
			end)
		end
	end)
end)

helpers.describe("the settings a request is sent with", function()
	helpers.it("name the active API entry in full", function()
		with_core({}, function(core, world)
			local active = entry("a", "keychain:a", "remote-model")
			active.base_url = "https://api.invalid/v1"
			world.set_remote({ active }, "a")
			helpers.assert_true(core.set_backend("api"))
			helpers.assert_eq(core.request_settings(), {
				backend = "api", entry = "a", provider = "openai", model = "remote-model",
				endpoint = "https://api.invalid/v1", key = "keychain:a",
			})
			world.remote.set_active_entry_id("")
			helpers.assert_eq(core.request_settings(), { backend = "api" })
		end)
	end)

	helpers.it("name the model and the address of the selected local server", function()
		with_core({}, function(core)
			helpers.assert_true(core.set_llm_model_ollama("ollama-model"))
			helpers.assert_true(core.set_llm_model_mlx("mlx-model"))
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_eq(core.request_settings(),
				{ backend = "ollama", model = "ollama-model", endpoint = "http://ollama.fixture" })
			helpers.assert_true(core.set_backend("mlx"))
			helpers.assert_eq(core.request_settings(),
				{ backend = "mlx", model = "mlx-model", endpoint = "http://mlx.fixture" })
		end)
	end)
end)
