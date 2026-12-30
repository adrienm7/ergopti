--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_local_ai_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports Local AI
--- DESCRIPTION:
--- The catalogue, installed model, readiness and one-token prediction ports of
--- the field probe.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")

local with_ports = World.with_ports
local manual_timers = World.manual_timers





-- ===========================
-- ===========================
-- ======= 1/ Local AI =======
-- ===========================
-- ===========================

--- A catalogue with unusable entries around four usable models.
local function catalogue()
	local function model(name, runtime, gb)
		return { name = name, runtime = runtime, hardware_requirements = {
			ollama = { download_gb = gb }, mlx = { download_gb = gb } } }
	end
	return {
		{ families = "none" },
		{ families = { { models = "none" }, { models = {
			model("Big", "big:1", 9), model("NoRuntime", nil, 0.1), { name = "NoSizes", runtime = "nosizes:1" },
			model("NoSize", "nosize:1", "unknown"), model(12, "number:1", 0.2), model("Small", "small:1", "1.5"),
		} } } },
		{ families = { { models = { model("Middle", "middle:1", 4), model("Tiny", "tiny:1", 1) } } } },
	}
end

--- The catalogue owners plus the given extra doubles.
local function ai_world(extra, script)
	script = script or {}
	local world = { modules = {
		["core.fs.engine.paths"] = { shared_llm_path = function(name)
			script.asked_name = name
			if script.no_path then return nil end
			return "/shared/" .. name
		end },
		["core.fs.adapters.file_system"] = { read = function(path)
			script.read_path = path
			if script.unreadable then return nil end
			return "BYTES"
		end },
		["core.text.engine.json"] = { decode = function(text)
			assert(text == "BYTES")
			return catalogue()
		end },
		["ai.engine.local_servers.model_catalogue"] = { runtime_name = function(model, backend)
			script.backends = script.backends or {}
			script.backends[backend] = true
			return model.runtime
		end },
	} }
	for name, double in pairs(extra) do world.modules[name] = double end
	return world, script
end

helpers.describe("field probe ports: local AI facts", function()
	local function facts_world(installed_answer, manager, script)
		return ai_world({
			["ai.engine.ollama.binary"] = { resolve = function() return "/bin/ollama", "why", "source" end },
			["ai.engine.local_servers.mlx_deps_checker"] = { runtime_installed = installed_answer },
			["ai.ui.menu"] = { active_models_manager = manager },
		}, script)
	end

	helpers.it("counts the installed MLX models of the catalogue", function()
		local asked = {}
		local world, script = facts_world(function() return true end, function()
			return { mlx_model_installed = function(name)
				asked[#asked + 1] = name
				if name == "Big" then return "yes" end
				return name == "Tiny"
			end }
		end)
		with_ports(world, function(ports)
			helpers.assert_eq(ports.ai_facts(), { ollama_path = "/bin/ollama", mlx_runtime = true, mlx_installed = 1 })
		end)
		helpers.assert_eq(asked, { "Tiny", "Small", "Middle", "Big" }, "usable models, smallest download first")
		helpers.assert_eq(script.backends, { mlx = true })
		helpers.assert_eq(script.asked_name, "models.json")
		helpers.assert_eq(script.read_path, "/shared/models.json")
	end)

	helpers.it("leaves out what cannot be read without starting anything", function()
		local managers = { function() return nil end, function() return {} end }
		for _, manager in ipairs(managers) do
			with_ports((facts_world(function() error("boom") end, manager)), function(ports)
				helpers.assert_eq(ports.ai_facts(), { ollama_path = "/bin/ollama" })
			end)
		end
		with_ports((facts_world(function() return "yes" end, function() return nil end)), function(ports)
			helpers.assert_eq(ports.ai_facts().mlx_runtime, false)
		end)
	end)

	helpers.it("counts none with no readable catalogue", function()
		for _, script in ipairs({ { no_path = true }, { unreadable = true } }) do
			local manager = function() return { mlx_model_installed = function() return true end } end
			with_ports((facts_world(function() return false end, manager, script)), function(ports)
				helpers.assert_eq(ports.ai_facts().mlx_installed, 0)
			end)
			if script.no_path then helpers.assert_nil(script.read_path, "no path, no read") end
		end
	end)

	helpers.it("lists the running Ollama after forgetting the last listing", function()
		local calls, listing = {}, nil
		with_ports({ modules = { ["ai.engine.api.ollama"] = {
			forget_local_models = function() calls[#calls + 1] = "forget" end,
			refresh_local_models = function(done) calls[#calls + 1] = "refresh"; done(listing) end,
		} } }, function(ports)
			local answers = {}
			for _, value in ipairs({ true, "yes" }) do
				listing = value
				ports.ollama_refresh(function(listed) answers[#answers + 1] = listed end)
			end
			helpers.assert_eq(answers, { true, false })
		end)
		helpers.assert_eq(calls, { "forget", "refresh", "forget", "refresh" })
	end)

	helpers.it("names the smallest installed Ollama model", function()
		local installed = { ["middle:1"] = true, ["big:1"] = true, ["tiny:1"] = "yes" }
		local world, script = ai_world({ ["ai.engine.api.ollama"] = {
			local_model_installed = function(name) return installed[name] end,
		} })
		with_ports(world, function(ports)
			helpers.assert_eq(ports.ollama_installed_model(), "middle:1")
			installed = {}
			helpers.assert_nil(ports.ollama_installed_model())
		end)
		helpers.assert_eq(script.backends, { ollama = true })
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Prediction =======
-- =============================
-- =============================

--- Runs prediction_readiness over a scripted engine.
local function readiness(script)
	local run = { calls = {} }
	local engine = script.engine
	if engine == nil then
		engine = {
			get_llm_enabled = function() return script.enabled end,
			get_llm_runtime_setting = function(key) return "source", script.settings[key] end,
		}
	end
	with_ports({ modules = {
		["ai.engine.prediction.engine"] = engine,
		["ai.engine"] = { get_backend = function() return script.backend end },
		["ai.engine.api.ollama"] = {
			forget_local_models = function() end,
			refresh_local_models = function(done) run.calls[#run.calls + 1] = "refresh"; done(script.listed) end,
			local_model_installed = function(name) run.asked = name; return script.installed end,
		},
		["ai.ui.menu"] = { active_models_manager = function() return script.manager end },
	} }, function(ports)
		package.loaded["ai.engine.prediction.engine"] = engine or nil
		ports.prediction_readiness(function(facts)
			run.calls[#run.calls + 1] = "answer"
			run.facts = facts
		end)
	end)
	return run
end

helpers.describe("field probe ports: prediction readiness", function()
	local settings = { llm_model = "m:1", llm_display_model_name = "Shown" }

	helpers.it("reports an absent engine", function()
		for _, engine in ipairs({ false, {} }) do
			local run = readiness({ engine = engine })
			helpers.assert_eq(run.facts, { enabled = false, backend = "absent", installed = false })
			helpers.assert_eq(run.calls, { "answer" })
		end
	end)

	helpers.it("lists nothing while predictions are off or no model is chosen", function()
		for _, case in ipairs({ { false, "m:1" }, { "yes", "m:1" }, { true, "" }, { true, false } }) do
			local run = readiness({ enabled = case[1], backend = "ollama", listed = true, installed = true,
				settings = { llm_model = case[2] or nil } })
			helpers.assert_eq(run.facts, { enabled = case[1] == true, backend = "ollama", installed = false })
			helpers.assert_eq(run.calls, { "answer" })
		end
	end)

	helpers.it("asks the Ollama listing for the chosen model", function()
		for _, case in ipairs({ { true, true, true }, { false, true, false }, { true, "yes", false } }) do
			local run = readiness({ enabled = true, backend = "ollama", listed = case[1], installed = case[2],
				settings = settings })
			helpers.assert_eq(run.facts, { enabled = true, backend = "ollama", installed = case[3] })
			helpers.assert_eq(run.calls, { "refresh", "answer" })
			if case[1] then helpers.assert_eq(run.asked, "m:1") end
		end
	end)

	helpers.it("asks the MLX manager for the displayed model", function()
		local asked
		local manager = { mlx_model_installed = function(name) asked = name; return true end }
		local run = readiness({ enabled = true, backend = "mlx", manager = manager, settings = settings })
		helpers.assert_eq(run.facts, { enabled = true, backend = "mlx", installed = true })
		helpers.assert_eq(asked, "Shown")
		for _, other in ipairs({ false, {}, { mlx_model_installed = function() return 1 end } }) do
			run = readiness({ enabled = true, backend = "mlx", manager = other or nil, settings = settings })
			helpers.assert_eq(run.facts.installed, false)
		end
		run = readiness({ enabled = true, backend = "remote", manager = manager, settings = settings })
		helpers.assert_eq(run.facts, { enabled = true, backend = "remote", installed = false })
		helpers.assert_eq(run.calls, { "answer" })
	end)
end)

--- Runs ollama_predict over a manual clock and request.
local function predict(drive)
	local timer, timers, cancelled = manual_timers()
	local run = { answers = {}, timers = timers, cancelled = cancelled, clock = 5e6 }
	with_ports({
		hs = { timer = { absoluteTime = function() return run.clock end } },
		modules = {
			["core.events.timer_scheduler"] = timer,
			["ai.engine.api.ollama"] = { request_raw = function(...)
				run.request = { ... }
			end },
		},
	}, function(ports)
		ports.ollama_predict("m:1", "text", function(...) run.answers[#run.answers + 1] = { ... } end)
		drive(run, run.request[7], run.request[8])
	end)
	return run
end

helpers.describe("field probe ports: one-token prediction", function()
	helpers.it("requests one token and answers once with the elapsed time", function()
		local run = predict(function(run, on_success, on_failure)
			run.clock = 30e6
			on_success()
			on_failure()
			run.timers[1].fn()
		end)
		helpers.assert_eq({ table.unpack(run.request, 1, 6) }, { "m:1", "", "text", "", 0, 1 })
		helpers.assert_eq(run.answers, { { true, nil, 25 } })
		helpers.assert_eq(run.timers[1].seconds, 60)
		helpers.assert_eq(#run.cancelled, 1)
	end)

	helpers.it("names a failed request", function()
		local run = predict(function(run, _, on_failure)
			run.clock = 6e6
			on_failure()
		end)
		helpers.assert_eq(run.answers, { { false, "request_failed", 1 } })
	end)

	helpers.it("names the timeout and ignores a later answer", function()
		local run = predict(function(run, on_success)
			run.clock = 7e6
			run.timers[1].fn()
			on_success()
		end)
		helpers.assert_eq(run.answers, { { false, "timeout", 2 } })
		helpers.assert_eq(#run.cancelled, 0)
	end)
end)
