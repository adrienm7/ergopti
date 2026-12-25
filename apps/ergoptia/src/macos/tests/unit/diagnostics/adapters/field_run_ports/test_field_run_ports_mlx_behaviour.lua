--- tests/unit/diagnostics/adapters/field_run_ports/test_field_run_ports_mlx_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Ports MLX Steps
--- DESCRIPTION:
--- The MLX runtime and model steps of the field run: verdicts, codes and the
--- calls each one makes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_run_ports_world")

local with_ports = World.with_ports
local file_system = World.file_system

local LOG = "diagnostics.adapters.field_run_ports"





-- ============================
-- ============================
-- ======= 1/ MLX steps =======
-- ============================
-- ============================

--- Runs one MLX step.
--- @param id string "mlx_runtime" or "mlx_model".
--- @param script table
local function mlx(id, script)
	local seen = { stopped = 0 }
	local files = { ["/active"] = script.active }
	local fs = file_system(files, script.fs)
	local manager = {
		mlx_model_installed = function(name)
			seen.installed_asked = name
			return script.preexisting
		end,
		pull_mlx_model = function(name, on_success, on_failure)
			seen.pulled = name
			if script.serves then files["/active"] = script.serves end
			if script.download then return on_failure(script.download) end
			on_success()
		end,
	}
	local world = { model = script.model, modules = {
		["core.fs.adapters.file_system"] = fs,
		["settings.engine.paths"] = { get = function() return script.path == nil and "/active" or script.path or nil end },
		["ai.engine.api.backend_detector"] = { mlx_support = function()
			if script.support == "raise" then error("detector") end
			return script.support
		end },
		["ai.engine.local_servers.mlx_deps_checker"] = {
			runtime_installed = function() return script.runtime end,
			get_failure_cause = function() return script.cause end,
		},
		["ai.ui.menu.runtime_install_offer"] = { select_mlx = function(done)
			if script.accepted == false then return false end
			done(script.ok)
			return true
		end },
		["ai.engine"] = {
			get_backend = function() return script.backend or "ollama" end,
			get_runtime_llm_enabled = function() return script.enabled end,
		},
		["ai.ui.menu"] = {
			active_models_manager = function() return (not script.no_menu) and manager or nil end,
			stop_mlx_server = function(done)
				seen.stopped = seen.stopped + 1
				done(script.stop ~= false)
			end,
		},
	} }
	local answers = {}
	local run = with_ports(world, function(ports)
		local ok, err = pcall(ports.run_step, { id = id, kind = "ai" }, function(verdict, codes, report)
			answers[#answers + 1] = { verdict = verdict, codes = codes, report = report }
		end)
		seen.error = not ok and err or nil
	end)
	helpers.assert_true(#answers <= 1, "at most one answer")
	seen.fs, seen.files, seen.run = fs, files, run
	return answers[1], seen
end

helpers.describe("field run ports: MLX runtime step", function()
	helpers.it("skips where MLX cannot run", function()
		for _, support in ipairs({ false, "raise" }) do
			for _, id in ipairs({ "mlx_runtime", "mlx_model" }) do
				helpers.assert_eq(mlx(id, { support = support, runtime = true }),
					{ verdict = "skip", codes = { "mlx_unsupported_here" } })
			end
		end
	end)

	helpers.it("names the bootstrap's outcome", function()
		helpers.assert_eq(mlx("mlx_runtime", { ok = true, runtime = true }),
			{ verdict = "pass", codes = { "runtime_reused" } })
		helpers.assert_eq(mlx("mlx_runtime", { ok = true, runtime = false }),
			{ verdict = "pass", codes = { "runtime_installed" } })
		helpers.assert_eq(mlx("mlx_runtime", { ok = "yes", cause = { kind = "disk" } }),
			{ verdict = "fail", codes = { "bootstrap_failed", "cause_disk" } })
		for _, cause in ipairs({ false, {}, "text" }) do
			helpers.assert_eq(mlx("mlx_runtime", { ok = false, cause = cause or nil }).codes,
				{ "bootstrap_failed", "cause_unknown" })
		end
		helpers.assert_eq(mlx("mlx_runtime", { accepted = false }),
			{ verdict = "fail", codes = { "bootstrap_refused" } })
	end)
end)

local model = { name = "LFM", download_gb = 0.4 }
local function script(extra)
	local base = { runtime = true, model = model, active = "mine", serves = "served" }
	for key, value in pairs(extra) do base[key] = value end
	return base
end

helpers.describe("field run ports: MLX model step outcomes", function()
	helpers.it("skips or fails before any download", function()
		for _, case in ipairs({
			{ { no_menu = true }, "skip", "ai_menu_absent" },
			{ { runtime = false }, "skip", "runtime_not_ready" },
			{ { backend = "mlx", enabled = true }, "skip", "mlx_backend_in_use" },
			{ { model = false }, "fail", "no_catalogue_model" },
		}) do
			local extra = case[1]
			local case_script = script(extra)
			if extra.model == false then case_script.model = nil end
			local answer, seen = mlx("mlx_model", case_script)
			helpers.assert_eq(answer, { verdict = case[2], codes = { case[3] } })
			helpers.assert_nil(seen.pulled)
		end
	end)

	helpers.it("downloads with MLX selected but not predicting, and looks for an installed model", function()
		local answer, seen = mlx("mlx_model", script({ backend = "mlx", enabled = false, preexisting = true }))
		helpers.assert_eq(answer, { verdict = "pass", report = { model = "LFM", download_gb = 0.4 }, codes = {
			"model_preexisting", "downloaded_and_served", "server_stopped", "model_kept",
			"active_model_restored" } })
		helpers.assert_eq(seen.pulled, "LFM")
		helpers.assert_eq(seen.run.smallest, { "mlx" })
		helpers.assert_eq(seen.run.logs, { { "info", LOG,
			"The MLX model step put the active-model file back (%s).", "rewritten" } })
		seen.run.installed_filter({ name = "Other" })
		helpers.assert_eq(seen.installed_asked, "Other")
	end)

	helpers.it("says the file was removed, kept, or could not be put back", function()
		local removing = script({})
		removing.active = nil
		local answer, seen = mlx("mlx_model", removing)
		helpers.assert_eq(answer.codes[#answer.codes], "active_model_restored")
		helpers.assert_eq(seen.run.logs[1][4], "removed")
		helpers.assert_eq(seen.fs.calls, { { "delete", "/active" } })

		local untouched = script({})
		untouched.serves = nil
		answer, seen = mlx("mlx_model", untouched)
		helpers.assert_eq(answer.verdict, "pass")
		helpers.assert_eq(answer.codes[#answer.codes], "active_model_kept")
		helpers.assert_eq(#seen.fs.calls, 0)

		answer, seen = mlx("mlx_model", script({ fs = { write = "yes" } }))
		helpers.assert_eq(answer.verdict, "fail")
		helpers.assert_eq(answer.codes[#answer.codes], "active_model_restore_failed")
		helpers.assert_eq(seen.run.logs,
			{ { "error", LOG, "The MLX model step could not put the active-model file back." } })
	end)
end)

helpers.describe("field run ports: MLX model step failures", function()
	helpers.it("fails on a refused server stop or a failed download, restoring the file", function()
		local answer, seen = mlx("mlx_model", script({ stop = false }))
		helpers.assert_eq(answer.verdict, "fail")
		helpers.assert_eq(answer.codes, { "model_absent", "downloaded_and_served", "server_stop_refused",
			"model_kept", "active_model_restored" })
		helpers.assert_eq(seen.files["/active"], "mine")
		answer, seen = mlx("mlx_model", script({ download = "network" }))
		helpers.assert_eq(answer.verdict, "fail")
		helpers.assert_eq(answer.codes, { "model_absent", "download_network", "active_model_restored" })
		helpers.assert_eq(seen.stopped, 0)
		helpers.assert_eq(seen.files["/active"], "mine")
	end)

	helpers.it("downloads nothing when the active-model file cannot be captured", function()
		for _, case in ipairs({
			{ { path = false }, "config path MlxActiveModelPath is unresolved" },
			{ { path = "" }, "config path MlxActiveModelPath is unresolved" },
			{ { fs = { status = { ["/active"] = "denied" } } }, "the MLX active-model file is unreadable" },
		}) do
			local answer, seen = mlx("mlx_model", script(case[1]))
			helpers.assert_nil(answer)
			helpers.assert_eq(seen.error, case[2])
			helpers.assert_nil(seen.pulled)
		end
	end)
end)
