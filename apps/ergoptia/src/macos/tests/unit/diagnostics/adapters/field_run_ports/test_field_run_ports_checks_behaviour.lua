--- tests/unit/diagnostics/adapters/field_run_ports/test_field_run_ports_checks_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Ports Check Runners
--- DESCRIPTION:
--- The field check and diagnostics steps of the field run: verdicts, codes,
--- reports and the calls each one makes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_run_ports_world")

local with_ports = World.with_ports
local step = World.step





-- ================================
-- ================================
-- ======= 1/ Check runners =======
-- ================================
-- ================================

helpers.describe("field run ports: field check step", function()
	local function engine(script, seen)
		return { modules = { ["diagnostics.engine.field_check.field_check"] = {
			STATE_FAIL = "failed",
			run = function(check, ports, done)
				seen.check, seen.ports = check, ports
				if script.result then done(script.result); return true end
				done({ passed = false, steps = {} })
				return false
			end,
			is_running = function() return script.running end,
		} } }
	end

	helpers.it("names each failed item of the check and passes its result on", function()
		for _, passed in ipairs({ true, false }) do
			local result = { passed = passed, steps = {
				{ id = "a", state = "passed" }, { id = "b", state = "failed" }, { id = "c", state = "failed" } } }
			local seen = {}
			local answer = step(engine({ result = result }, seen), { kind = "field_check", check = "storage" })
			helpers.assert_eq(answer.verdict, passed and "pass" or "fail")
			helpers.assert_eq(answer.codes, { "fail_b", "fail_c" })
			helpers.assert_true(answer.report == result)
			helpers.assert_eq(seen, { check = "storage", ports = "check-ports" })
		end
	end)

	helpers.it("says whether a refused check was busy", function()
		for _, case in ipairs({ { true, "check_busy" }, { false, "check_refused" } }) do
			local answers = {}
			local world = engine({ running = case[1] }, {})
			world.modules["diagnostics.engine.field_check.field_check"].run = function() return false end
			with_ports(world, function(ports)
				ports.run_step({ kind = "field_check" }, function(verdict, codes)
					answers[#answers + 1] = { verdict, codes }
				end)
			end)
			helpers.assert_eq(answers, { { "fail", { case[2] } } })
		end
	end)
end)

helpers.describe("field run ports: diagnostics step", function()
	helpers.it("collects the complete snapshot and keeps its share projection", function()
		for _, sections in ipairs({ { issues = { warn_count = 4, err_count = 1 } }, "none" }) do
			local seen = {}
			local snapshot = { sections = sections }
			local answer = step({ modules = {
				["diagnostics.ui.healthcheck.core"] = {
					config = function() return { schema = "schema" } end,
					run = function(options) seen.options = options; return snapshot end,
					last_phase_a = function() return { ms = 2, budget_ms = 5 } end,
				},
				["diagnostics.engine.healthcheck.share"] = { snapshot = function(full, schema)
					seen.shared = { full, schema }
					return "safe"
				end },
			} }, { kind = "diagnostics" })
			local counted = type(sections) == "table"
			helpers.assert_eq(answer.verdict, "pass")
			helpers.assert_eq(answer.codes, { counted and "warnings_4" or "warnings_0",
				counted and "errors_1" or "errors_0", "phase_a_ms_2" })
			helpers.assert_eq(answer.report, "safe")
			helpers.assert_eq(seen.options, { complete_local = true })
			helpers.assert_true(seen.shared[1] == snapshot)
			helpers.assert_eq(seen.shared[2], "schema")
		end
	end)

	helpers.it("needs both the duration and the budget, and fails only over it", function()
		with_ports({}, function(_, _, Module)
			for _, phase in ipairs({ { ms = 3 }, { budget_ms = 3 }, { ms = "3", budget_ms = 5 }, "none" }) do
				helpers.assert_eq({ Module.diagnostics_codes({}, phase) },
					{ "fail", { "warnings_0", "errors_0", "fail_phase_a_unmeasured" } })
			end
			helpers.assert_eq({ Module.diagnostics_codes({}, { ms = 5, budget_ms = 5 }) },
				{ "pass", { "warnings_0", "errors_0", "phase_a_ms_5" } })
		end)
	end)

	helpers.it("names the five costliest collectors and leaves the measure in order", function()
		with_ports({}, function(_, _, Module)
			local collectors = {}
			for index, ms in ipairs({ 1, 6, 2, 5, 3, 4 }) do collectors[index] = { name = "c" .. ms, ms = ms } end
			local _, codes = Module.diagnostics_codes({}, { ms = 21.4, budget_ms = 100, collectors = collectors })
			helpers.assert_eq(codes, { "warnings_0", "errors_0", "phase_a_ms_21", "phase_a_c6_6.0", "phase_a_c5_5.0",
				"phase_a_c4_4.0", "phase_a_c3_3.0", "phase_a_c2_2.0" })
			helpers.assert_eq(collectors[1].name, "c1")
		end)
	end)

	helpers.it("refuses a step no runner knows", function()
		with_ports({}, function(ports)
			local ok, err = pcall(ports.run_step, { id = "nope", kind = "ai" }, function() end)
			helpers.assert_eq({ ok, err }, { false, "no runner for step nope" })
		end)
	end)
end)
