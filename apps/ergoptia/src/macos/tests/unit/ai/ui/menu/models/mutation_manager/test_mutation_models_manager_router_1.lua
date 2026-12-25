--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_models_manager_router_1.lua

--- ==============================================================================
--- MODULE: Models Manager Router Behaviour
--- DESCRIPTION:
--- Behaviour of the models manager: router. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.manager_fixture")
local Kit = require("tests.support.ai.models_mutation.manager_kit")

local eq, raises, same, preset_catalogue, with_owners = Kit.eq, Kit.raises, Kit.same, Kit.preset_catalogue, Kit.with_owners





helpers.describe("models manager: presets per backend", function()
	helpers.it("keeps only MLX-capable models when MLX is active, dropping empty groups", function()
		Fixture.with({ catalogue = preset_catalogue }, function(f)
			same(f.manager.get_presets(), preset_catalogue)
			f.backend = "api"
			same(f.manager.get_presets(), preset_catalogue)
			f.backend = "mlx"
			eq(f.manager.get_presets(), { { label = "Kept", families = { { label = "F1",
				models = { { name = "a", urls = { mlx = "https://h/o/a" } } } } } } })
			same(f.manager.get_all_presets(), preset_catalogue)
		end)
	end)
end)

helpers.describe("models manager: installed models", function()
	helpers.it("reads the active backend's list, never nil", function()
		Fixture.with({}, function(f)
			same(f.manager.get_installed_models(), f.ollama.installed)
			f.backend = "api"
			same(f.manager.get_installed_models(), f.ollama.installed)
			f.backend = "mlx"
			same(f.manager.get_installed_models(), f.mlx.installed)
			f.mlx.installed = nil
			eq(f.manager.get_installed_models(), {})
			f.backend, f.ollama.installed = "ollama", nil
			eq(f.manager.get_installed_models(), {})
		end)
	end)

	helpers.it("reads either backend's list by name and refuses any other", function()
		Fixture.with({}, function(f)
			f.backend = "mlx"
			same(f.manager.backend_installed_models("mlx"), f.mlx.installed)
			same(f.manager.backend_installed_models("ollama"), f.ollama.installed)
			f.mlx.installed, f.ollama.installed = nil, nil
			eq(f.manager.backend_installed_models("mlx"), {})
			eq(f.manager.backend_installed_models("ollama"), {})
			raises(function() f.manager.backend_installed_models("api") end,
				"models_manager.backend_installed_models: unknown local backend api")
		end)
	end)

	helpers.it("finds a model under its display name, backend name or latest tag", function()
		Fixture.with({}, function(f)
			local display, actual = "big:8b", "big:8b-q4"
			local function both(expected)
				eq(f.manager.is_model_installed(display), expected)
				eq(f.manager.backend_model_installed("ollama", display), expected)
			end
			f.ollama.installed = {}
			both(false)
			f.ollama.installed = { [display] = true }
			both(true)
			f.ollama.installed = { [actual] = true }
			both(true)
			f.ollama.installed = { [actual .. ":latest"] = true }
			both(true)
			f.ollama.installed = { [display .. ":latest"] = true }
			both(false)
			f.ollama.installed = { [display] = "yes" }
			eq(f.manager.backend_model_installed("ollama", display), true)
			f.ollama.installed = { [actual] = "yes" }
			eq(f.manager.backend_model_installed("ollama", display), false)
			eq(f.manager.is_model_installed(display), "yes")
		end)
	end)

	helpers.it("resolves the MLX repository name when MLX is asked", function()
		Fixture.with({}, function(f)
			f.mlx.installed = { ["Big-8bit"] = true }
			eq(f.manager.backend_model_installed("mlx", "big:8b"), true)
			eq(f.manager.backend_model_installed("ollama", "big:8b"), false)
			f.backend = "mlx"
			eq(f.manager.is_model_installed("big:8b"), true)
			f.backend = "ollama"
			eq(f.manager.is_model_installed("big:8b"), false)
		end)
	end)
end)

helpers.describe("models manager: delegated actions", function()
	helpers.it("answers the MLX repository, the metadata and the RAM through their owners", function()
		Fixture.with({}, function(f)
			f.mlx.repo = "org/repo"
			eq(f.manager.get_mlx_repo("big:8b"), "org/repo")
			eq(f.mlx.calls, { { "get_mlx_repo", "big:8b" } })
			eq(f.manager.get_model_info("big:8b").params, 8)
			eq(f.manager.get_model_ram("big:8b"), 6)
			f.backend = "mlx"
			eq(f.manager.get_model_ram("big:8b"), 7)
		end)
	end)

	helpers.it("pulls a Hugging Face repository through MLX, false only when refused", function()
		Fixture.with({}, function(f)
			local s, c, o = function() end, function() end, {}
			eq(f.manager.pull_mlx_repo("o/r", s, c, o), true)
			local call = f.mlx.calls[1]
			eq({ call[1], call[2], call[3] }, { "pull_model", "o/r", "o/r" })
			same(call[4], s)
			same(call[5], c)
			same(call[6], o)
			f.mlx.pull_result = false
			eq(f.manager.pull_mlx_repo("o/r"), false)
			eq(f.ollama.calls, {})
		end)
	end)

	helpers.it("pulls an Ollama model only when the server accepts it, and needs a name", function()
		Fixture.with({}, function(f)
			local s, c, o = function() end, function() end, {}
			f.ollama.pull_result = true
			eq(f.manager.pull_ollama_model("m", s, c, o), true)
			local call = f.ollama.calls[1]
			eq({ call[1], call[2], call[3] }, { "pull_model", "m", "m" })
			same(call[4], s)
			same(call[5], c)
			same(call[6], o)
			f.ollama.pull_result = "yes"
			eq(f.manager.pull_ollama_model("m"), false)
			local refusal = "models_manager.pull_ollama_model: a model name is required"
			raises(function() f.manager.pull_ollama_model(nil) end, refusal)
			raises(function() f.manager.pull_ollama_model(3) end, refusal)
			raises(function() f.manager.pull_ollama_model("") end, refusal)
			eq(#f.ollama.calls, 2)
		end)
	end)

	helpers.it("deletes from the named backend and lists the last read Ollama names", function()
		Fixture.with({}, function(f)
			local done = function() end
			f.ollama.delete_result = true
			f.backend = "mlx"
			eq(f.manager.delete_ollama_model("m", done), true)
			eq(f.ollama.calls[1][2], "m")
			same(f.ollama.calls[1][3], done)
			f.ollama.delete_result = 1
			eq(f.manager.delete_ollama_model("m"), false)
			f.ollama.names = { "a" }
			same(f.manager.ollama_installed_model_names(), f.ollama.names)
			f.backend = "ollama"
			f.mlx.delete_result = true
			eq(f.manager.delete_mlx_model("big:8b"), true)
			eq(f.mlx.calls[1], { "delete_model", "big:8b" })
			f.mlx.delete_result = "yes"
			eq(f.manager.delete_mlx_model("big:8b"), false)
		end)
	end)
end)

helpers.describe("models manager: delegated actions", function()
	helpers.it("deletes through the active backend", function()
		Fixture.with({}, function(f)
			f.ollama.delete_result, f.mlx.delete_result = "from-ollama", "from-mlx"
			eq(f.manager.delete_model("x"), "from-ollama")
			f.backend = "api"
			eq(f.manager.delete_model("x"), "from-ollama")
			f.backend = "mlx"
			eq(f.manager.delete_model("y"), "from-mlx")
			eq(f.mlx.calls, { { "delete_model", "y" } })
			eq(#f.ollama.calls, 2)
		end)
	end)

	helpers.it("downloads a catalogue model into MLX, whatever the active backend", function()
		Fixture.with({}, function(f)
			local s, c, o = function() end, function() end, {}
			f.mlx.repo = "org/repo"
			eq(f.manager.pull_mlx_model("shown", s, c, o), true)
			eq(f.mlx.calls[1], { "get_mlx_repo", "shown" })
			local call = f.mlx.calls[2]
			eq({ call[1], call[2], call[3] }, { "pull_model", "shown", "org/repo" })
			same(call[4], s)
			same(call[5], c)
			same(call[6], o)
			f.mlx.pull_result = false
			eq(f.manager.pull_mlx_model("shown"), false)
			eq(Fixture.lines(f, "error"), {})
		end)
	end)

	helpers.it("refuses a download with no MLX repository and says why", function()
		Fixture.with({}, function(f)
			local reasons = {}
			eq(f.manager.pull_mlx_model("shown", nil, function(...) reasons[#reasons + 1] = table.pack(...) end), false)
			eq(reasons, { { "unavailable", n = 1 } })
			eq(Fixture.label_count(f, "MLX download repository refusal"), 1)
			eq(Fixture.lines(f, "error"), { "MLX download refused: shown names no MLX repository." })
			eq(f.manager.pull_mlx_model(nil, nil, "not a function"), false)
			eq(Fixture.label_count(f, "MLX download repository refusal"), 1)
			eq(Fixture.lines(f, "error")[2], "MLX download refused: nil names no MLX repository.")
			eq(#f.mlx.calls, 2)
		end)
	end)

	helpers.it("reports the MLX cache of one model only on a literal true", function()
		Fixture.with({}, function(f)
			f.mlx.installed = { a = true, b = 1 }
			eq(f.manager.mlx_model_installed("a"), true)
			eq(f.manager.mlx_model_installed("b"), false)
			eq(f.manager.mlx_model_installed("c"), false)
			f.mlx.installed = nil
			eq(f.manager.mlx_model_installed("a"), false)
		end)
	end)
end)

helpers.describe("models manager: requirement checks", function()
	helpers.it("needs no local runtime for the API backend and reports success at once", function()
		Fixture.with({ backend = "api" }, function(f)
			local calls = 0
			eq(f.manager.check_requirements("m", function() calls = calls + 1 end, nil, {}), true)
			eq(calls, 1)
			eq(Fixture.label_count(f, "API backend requirement success"), 1)
			eq(Fixture.lines(f, "debug"), { "API backend: no local runtime requirement for m." })
			eq(f.manager.check_requirements("n"), true)
			eq(Fixture.label_count(f, "API backend requirement success"), 1)
			eq(#f.ollama.calls + #f.mlx.calls, 0)
		end)
	end)

	helpers.it("routes to the active local backend, Ollama for any other value", function()
		for _, case in ipairs({ { "mlx", "mlx", "ollama" }, { "ollama", "ollama", "mlx" },
			{ "other", "ollama", "mlx" } }) do
			Fixture.with({ backend = case[1] }, function(f)
				local s, c = function() end, function() end
				f.managers[case[2]].check_result = "answer"
				eq(f.manager.check_requirements("m", s, c, nil), "answer")
				local call = f.managers[case[2]].calls[1]
				eq(call[2], "m")
				same(call[3], s)
				same(call[4], c)
				eq(call[5], nil)
				eq(#f.managers[case[3]].calls, 0)
			end)
		end
	end)

	helpers.it("copies the options, translating only a known public owner", function()
		Fixture.with({}, function(f)
			local foreign = {}
			local opts = { requirement_owner = foreign, a = 1 }
			f.manager.check_requirements("m", nil, nil, opts)
			local seen = f.ollama.calls[1][5]
			helpers.assert_true(seen ~= opts, "the caller's table is not handed down")
			eq(seen.a, 1)
			same(seen.requirement_owner, foreign)
			f.manager.check_requirements("m", nil, nil, "text")
			eq(f.ollama.calls[2][5], "text")
			f.manager.check_requirements("m", nil, nil, { b = 2 })
			eq(f.ollama.calls[3][5], { b = 2 })
		end)
	end)

	helpers.it("forces the MLX check on MLX with its own owner, whatever the backend", function()
		Fixture.with({}, function(f)
			f.mlx.create_requirement_owner = function() return { "mlx-owner" } end
			f.ollama.create_requirement_owner = function() return { "ollama-owner" } end
			local public = f.manager.create_requirement_owner("x")
			local s, c = function() end, function() end
			local opts = { requirement_owner = public }
			f.mlx.check_result = "forced"
			eq(f.manager.force_mlx_check("m", s, c, opts), "forced")
			local call = f.mlx.calls[1]
			eq(call[2], "m")
			same(call[3], s)
			same(call[4], c)
			eq(call[5].requirement_owner, { "mlx-owner" })
			same(opts.requirement_owner, public)
			eq(#f.ollama.calls, 0)
		end)
	end)
end)

helpers.describe("models manager: requirement owners", function()
	helpers.it("creates one owner per backend under one public token", function()
		with_owners(function(f, made)
			local token = f.manager.create_requirement_owner("job")
			eq(type(token), "table")
			eq(made, { "job:mlx", "job:ollama" })
			eq(Fixture.lines(f, "error"), {})
		end)
	end)

	helpers.it("refuses a missing label, factory or owner", function()
		with_owners(function(f, made)
			eq(f.manager.create_requirement_owner(""), nil)
			eq(f.manager.create_requirement_owner(4), nil)
			eq(f.manager.create_requirement_owner(), nil)
			eq(made, {})
			local label = "Requirement-owner creation requires a label."
			eq(Fixture.lines(f, "error"), { label, label, label })
			f.refuse = "mlx"
			eq(f.manager.create_requirement_owner("job"), nil)
			f.refuse = "ollama"
			eq(f.manager.create_requirement_owner("job"), nil)
			f.refuse = nil
			local saved = f.mlx.create_requirement_owner
			f.mlx.create_requirement_owner = nil
			eq(f.manager.create_requirement_owner("job"), nil)
			f.mlx.create_requirement_owner = saved
			f.ollama.create_requirement_owner = 3
			eq(f.manager.create_requirement_owner("job"), nil)
			eq(Fixture.lines(f, "error")[4], "Backend requirement-owner factory is unavailable.")
			eq(Fixture.lines(f, "error")[5], "Backend requirement-owner factory is unavailable.")
			eq(#Fixture.lines(f, "error"), 5)
		end)
	end)

	helpers.it("pauses both backends with their own owners and combines the answers", function()
		local cases = {
			{ nil, nil, true, false },
			{ { true, true }, nil, true, true },
			{ nil, { true, true }, true, true },
			{ { false, false }, nil, false, false },
			{ nil, { false, false }, false, false },
			{ { 1, 1 }, nil, false, false },
			{ nil, { 1, 1 }, false, false },
		}
		for index, case in ipairs(cases) do
			with_owners(function(f)
				local token = f.manager.create_requirement_owner("job")
				f.pause_mlx, f.pause_ollama = case[1], case[2]
				local settled, had = f.manager.pause_requirements(token)
				eq(settled, case[3], "case " .. index)
				eq(had, case[4], "case " .. index)
				eq(f.paused, { { "mlx", { backend = "mlx" } }, { "ollama", { backend = "ollama" } } })
				eq(Fixture.lines(f, "error"), {})
			end)
		end
	end)

	helpers.it("logs a raising pause and still pauses the other backend", function()
		for _, case in ipairs({ { "mlx", "MLX" }, { "ollama", "Ollama" } }) do
			with_owners(function(f)
				local token = f.manager.create_requirement_owner("job")
				f["pause_" .. case[1]] = "throw"
				local settled, had = f.manager.pause_requirements(token)
				eq(settled, false)
				eq(had, false)
				eq(#f.paused, 2)
				local errors = Fixture.lines(f, "error")
				eq(#errors, 1)
				local prefix = case[2] .. " requirement pause raised: "
				eq(errors[1]:sub(1, #prefix), prefix)
				helpers.assert_true(errors[1]:find(case[1] .. " boom", 1, true) ~= nil)
				eq(errors[1]:sub(-1), ".")
			end)
		end
	end)
end)

helpers.describe("models manager: requirement owners", function()
	helpers.it("refuses a foreign token or a backend that cannot pause", function()
		with_owners(function(f)
			local token = f.manager.create_requirement_owner("job")
			local function refused(t)
				local settled, had = f.manager.pause_requirements(t)
				eq(settled, false)
				eq(had, false)
			end
			refused({})
			f.mlx.pause_requirements = nil
			refused(token)
			f.mlx.pause_requirements = function() return true end
			f.ollama.pause_requirements = nil
			refused(token)
			eq(f.paused, nil)
			local line = "Backend requirement pause primitive is unavailable."
			eq(Fixture.lines(f, "error"), { line, line, line })
		end)
	end)
end)
