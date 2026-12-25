--- tests/unit/diagnostics/adapters/field_run_ports/test_field_run_ports_ollama_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Ports Ollama Steps
--- DESCRIPTION:
--- The Ollama runtime and model steps of the field run: verdicts, codes and the
--- calls each one makes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_run_ports_world")

local step = World.step





-- ===============================
-- ===============================
-- ======= 1/ Ollama steps =======
-- ===============================
-- ===============================

--- Runs the ollama_runtime step.
--- @param script table { path, source, origin, before, accepted, ok, after_path, pending }
local function ollama_runtime(script)
	local seen = { resolved = 0, looks = 0 }
	local function install(name)
		return function(settle)
			seen.installed_by = name
			if script.accepted == false then return false end
			settle(script.ok == nil or script.ok)
			return true
		end
	end
	local answer, run = step({ modules = {
		["ai.engine.ollama.binary"] = {
			native_candidate = function()
				seen.looks = seen.looks + 1
				return nil, nil, seen.looks <= (script.pending or 0) and "pending" or "settled"
			end,
			resolve = function()
				seen.resolved = seen.resolved + 1
				if seen.resolved == 1 then return script.path, nil, script.source end
				return script.after_path, nil, "native"
			end,
		},
		["ai.engine.ollama.deps_checker"] = {
			runtime_available = function() return script.before end,
			get_state = function() return "broken" end,
			check_and_install_deps = install("checker"),
		},
		["ai.ui.menu.runtime_install_offer"] = { install_ollama = install("offer") },
		["core.lifecycle.engine.core.ollama_runtime_choice"] = { classify = function(source)
			seen.classified = source
			return script.origin
		end },
	} }, { id = "ollama_runtime", kind = "ai" })
	return answer, seen, run
end

helpers.describe("field run ports: Ollama runtime step", function()
	helpers.it("reuses a foreign Ollama through the checker, any other through the offer", function()
		local cases = {
			{ { path = "/brew/ollama", source = "brew", origin = "foreign" }, "checker" },
			{ { path = "/own/ollama", source = "managed", origin = "native" }, "offer" },
			{ { source = "brew", origin = "foreign" }, "offer" },
		}
		for _, case in ipairs(cases) do
			case[1].after_path = "/ollama"
			local answer, seen = ollama_runtime(case[1])
			helpers.assert_eq(seen.installed_by, case[2])
			helpers.assert_eq(answer.verdict, "pass")
		end
		local _, seen = ollama_runtime({ path = "/p", source = "brew", origin = "foreign", after_path = "/p" })
		helpers.assert_eq(seen.classified, "brew")
	end)

	helpers.it("names a runtime installed or reused with its source", function()
		for _, before in ipairs({ true, false }) do
			local answer = ollama_runtime({ before = before, after_path = "/ollama" })
			helpers.assert_eq(answer, { verdict = "pass",
				codes = { before and "runtime_reused" or "runtime_installed" }, report = { source = "native" } })
			answer = ollama_runtime({ before = before })
			helpers.assert_eq(answer, { verdict = "fail",
				codes = { before and "runtime_reused" or "runtime_installed", "runtime_unresolved" } })
		end
	end)

	helpers.it("fails on a refused or failed install", function()
		helpers.assert_eq(ollama_runtime({ accepted = false }), { verdict = "fail", codes = { "install_refused" } })
		helpers.assert_eq(ollama_runtime({ ok = false }),
			{ verdict = "fail", codes = { "install_failed", "state_broken" } })
		helpers.assert_eq(ollama_runtime({ ok = "yes" }).verdict, "fail")
	end)

	helpers.it("looks again every second, thirty times at most, while the metadata is pending", function()
		local answer, seen, run = ollama_runtime({ pending = 99 })
		helpers.assert_eq(answer.codes, { "runtime_installed", "metadata_pending" })
		helpers.assert_eq(seen.looks, 30)
		helpers.assert_eq(#run.timers, 29)
		helpers.assert_eq(run.timers[1], 1)
		answer, seen = ollama_runtime({ pending = 29, after_path = "/ollama" })
		helpers.assert_eq(answer.verdict, "pass")
		helpers.assert_eq(seen.looks, 30)
	end)
end)

--- Runs the ollama_model step.
--- @param script table { no_menu, path, pending, model, listings, pull }
local function ollama_model(script)
	local seen = { forgot = 0, asked = 0, ensured = 0, pulled = {} }
	local manager = { pull_ollama_model = function(name, on_success, on_failure)
		seen.pulled[#seen.pulled + 1] = name
		if script.pull then return on_failure(script.pull) end
		on_success()
	end }
	local world = { model = script.model, modules = {
		["ai.ui.menu"] = { active_models_manager = function() return (not script.no_menu) and manager or nil end },
		["ai.engine.ollama.binary"] = {
			native_candidate = function() return nil, nil, script.pending and "pending" or "settled" end,
			resolve = function() return script.path end,
		},
		["ai.engine.api.ollama"] = {
			forget_local_models = function() seen.forgot = seen.forgot + 1 end,
			verify_local_model = function(name, done)
				seen.asked = seen.asked + 1
				seen.name = name
				helpers.assert_eq(seen.forgot, seen.asked, "each listing is asked afresh")
				done(script.listings(seen.asked))
			end,
			ensure_running = function() seen.ensured = seen.ensured + 1 end,
		},
	} }
	local answer, run = step(world, { id = "ollama_model", kind = "ai" })
	return answer, seen, run
end

local MODEL = { name = "Tiny", runtime_name = "tiny:1", download_gb = 0.3 }

helpers.describe("field run ports: Ollama model step outcomes", function()
	helpers.it("skips without the menu or a runtime and fails without a model", function()
		helpers.assert_eq(ollama_model({ no_menu = true }), { verdict = "skip", codes = { "ai_menu_absent" } })
		helpers.assert_eq(ollama_model({}), { verdict = "skip", codes = { "runtime_absent" } })
		helpers.assert_eq(ollama_model({ pending = true }), { verdict = "skip", codes = { "metadata_pending" } })
		local answer, _, run = ollama_model({ path = "/o" })
		helpers.assert_eq(answer, { verdict = "fail", codes = { "no_catalogue_model" } })
		helpers.assert_eq(run.smallest, { "ollama" })
	end)

	helpers.it("pulls the smallest model and keeps it once the server lists it", function()
		local answer, seen = ollama_model({ path = "/o", model = MODEL,
			listings = function(n) return n > 1 end })
		helpers.assert_eq(answer, { verdict = "pass", codes = { "model_absent", "pulled", "model_kept" },
			report = { model = "tiny:1", download_gb = 0.3, started_server = false } })
		helpers.assert_eq(seen.pulled, { "tiny:1" })
		helpers.assert_eq(seen.name, "tiny:1")
		helpers.assert_eq(seen.ensured, 0)
	end)

	helpers.it("starts the server once and waits two seconds between listings", function()
		local answer, seen, run = ollama_model({ path = "/o", model = MODEL,
			listings = function(n) if n >= 4 then return true end end })
		helpers.assert_eq(answer.verdict, "pass")
		helpers.assert_eq(answer.codes[1], "model_preexisting")
		helpers.assert_eq(answer.report.started_server, true)
		helpers.assert_eq(seen.ensured, 1)
		helpers.assert_eq(run.timers, { 2, 2, 2 })
	end)

	helpers.it("gives up on a server after twenty listings", function()
		local answer, seen = ollama_model({ path = "/o", model = MODEL, listings = function() end })
		helpers.assert_eq(answer, { verdict = "fail", codes = { "server_unreachable" },
			report = { model = "tiny:1", download_gb = 0.3 } })
		helpers.assert_eq(seen.asked, 20)
		helpers.assert_eq(#seen.pulled, 0)
	end)

	helpers.it("names a failed pull and a model the server does not list afterwards", function()
		local answer = ollama_model({ path = "/o", model = MODEL, pull = "cancelled",
			listings = function() return false end })
		helpers.assert_eq(answer.verdict, "fail")
		helpers.assert_eq(answer.codes, { "model_absent", "pull_cancelled" })
		answer = ollama_model({ path = "/o", model = MODEL, listings = function() return false end })
		helpers.assert_eq(answer.verdict, "fail")
		helpers.assert_eq(answer.codes, { "model_absent", "not_listed_after_pull" })
		helpers.assert_eq(answer.report.model, "tiny:1")
	end)
end)
