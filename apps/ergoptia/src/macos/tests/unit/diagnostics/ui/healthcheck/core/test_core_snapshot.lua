--- tests/unit/diagnostics/ui/healthcheck/core/test_core_snapshot.lua

--- ==============================================================================
--- MODULE: Healthcheck Core Snapshot (macOS)
--- DESCRIPTION:
--- Phase A: the exact synchronous snapshot, its timings, its failures and the
--- completion a report without a page asks for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.support.diagnostics.healthcheck_core_contract")
local Fixture = require("tests.support.diagnostics.healthcheck_core_fixture")

local ADAPTERS = Contract.ADAPTERS
local with_core = Fixture.with_core
local logged = Fixture.logged





-- ===========================================
-- ===========================================
-- ======= 1/ The Synchronous Snapshot =======
-- ===========================================
-- ===========================================

helpers.describe("healthcheck core: the synchronous snapshot", function()
	helpers.it("has nothing to report before the first collection", function()
		with_core(function(core)
			helpers.assert_nil(core.last_phase_a())
		end)
	end)

	helpers.it("builds the exact phase A snapshot and reads nothing of the local state", function()
		with_core(function(core, w)
			w.now = 1042
			local snapshot = core.run()
			helpers.assert_eq(snapshot, {
				schema_version = 7, driver = "macos", generated_at = "2026-01-02T03:04:05Z",
				detailed = false, extensive = false,
				probes = { asked = { true, "macos", false } },
				sections = {
					paths = { diagnostics_dir = "/d" }, versions = {}, hardware = { arch = "arm64" },
					system = { os = "mac" }, input = {}, features = { items = { "f" } },
					configuration_files = { items = {} }, configuration = { items = {} },
					unavailable = { items = { "u" } }, ai = { model = "m" }, network = {},
					permissions = { items = {} }, peripherals = { items = {} }, issues = { recent = {} },
					developer = { modules_disabled = {}, log_level = "WARNING", detailed_log = "detailed-answer",
						ring_lines = 3, phase_a_ms = 0,
						event_tap_telemetry = core.event_tap_telemetry("1.1.1").summary },
				},
			})
			helpers.assert_eq(w.events, { "collect:paths", "collect:hardware", "collect:system",
				"collect:features", "collect:platform_coverage", "collect:ai" })
			helpers.assert_eq(w.collected.paths[1], "diag-sub")
			helpers.assert_eq(w.collected.system[1], false)
			helpers.assert_eq(w.collected.system[2], 42, "uptime since the module loaded")
			helpers.assert_true(w.checked[1] == snapshot and w.checked[2] == w.schema)
			helpers.assert_eq(logged(w, "start"), { "Collecting the diagnostics…" })
			helpers.assert_eq(logged(w, "success"), { "Diagnostics collected in 0.0 ms." })
			helpers.assert_eq(logged(w, "info"), {})
			helpers.assert_eq(logged(w, "error"), {})
			helpers.assert_eq(w.logs[1].tag, "healthcheck")
			helpers.assert_eq(w.detail_args[1], "WARNING")
			helpers.assert_eq(w.detail_args[2], "entry:script.log_level")
			helpers.assert_true(w.detail_args[3] == require("core.logger.engine"))
		end)
	end)

	helpers.it("takes the flags only when they are true, and keeps the menu state", function()
		with_core(function(core, w)
			local state = { "menu" }
			local snapshot = core.run({ detailed = true, extensive = true, state = state })
			helpers.assert_eq(snapshot.detailed, true)
			helpers.assert_eq(snapshot.extensive, true)
			helpers.assert_eq(snapshot.probes.asked[3], true)
			helpers.assert_eq(w.collected.system[1], true)
			helpers.assert_true(w.collected.features[1] == state)
			local loose = core.run({ detailed = 1, extensive = "yes", state = "no", complete_local = 1, local_state = 1 })
			helpers.assert_eq(loose.detailed, false)
			helpers.assert_eq(loose.extensive, false)
			helpers.assert_eq(loose.sections.versions, {})
			helpers.assert_nil(w.configuration)
			helpers.assert_true(w.collected.features[1] == state, "the last menu state is kept")
		end)
	end)
end)

helpers.describe("healthcheck core: collectors and timings", function()
	helpers.it("loses only the section whose collector raises", function()
		with_core(function(core, w)
			w.raising = "hardware"
			local snapshot = core.run()
			helpers.assert_eq(snapshot.sections.hardware, {})
			helpers.assert_eq(snapshot.sections.system, { os = "mac" })
			helpers.assert_eq(logged(w, "error"),
				{ "Diagnostics collector 'hardware' raised: hardware exploded — section left empty." })
		end)
	end)

	helpers.it("leaves the log level out when none matches, and an empty ring counts zero", function()
		with_core(function(core, w)
			w.logger.current_level = -1
			w.ring = nil
			local developer = core.run().sections.developer
			helpers.assert_nil(developer.log_level)
			helpers.assert_eq(developer.ring_lines, 0)
		end)
	end)

	helpers.it("hands the issue reader the logger's sources", function()
		with_core(function(core, w)
			core.run()
			local ports = w.issue_ports
			helpers.assert_eq(ports.limits_path(), "/shared/diagnostics/data/recent_issues.json")
			helpers.assert_eq(ports.errors_path(), "/logs/errors.log")
			helpers.assert_true(ports.ring() == w.ring)
			helpers.assert_eq(ports.session_issues(), "session-issues")
			helpers.assert_true(ports.logger == w.logger)
			helpers.assert_eq(ports.tag, "healthcheck")
		end)
	end)

	helpers.it("times each collector and reports over budget only above it", function()
		with_core(function(core, w)
			w.cost = { paths = 2, hardware = 3 }
			local snapshot = core.run()
			helpers.assert_eq(snapshot.sections.developer.phase_a_ms, 5)
			helpers.assert_eq(logged(w, "info"), {}, "the budget itself is allowed")
			local report = core.last_phase_a()
			helpers.assert_eq(report.ms, 5)
			helpers.assert_eq(report.budget_ms, 5)
			helpers.assert_eq(#report.collectors, 8)
			helpers.assert_eq(report.collectors[1], { name = "paths", ms = 2 })
			helpers.assert_eq(report.collectors[2], { name = "hardware", ms = 3 })
			helpers.assert_eq(report.collectors[3], { name = "system", ms = 0 })
			helpers.assert_eq(report.collectors[7], { name = "issues", ms = 0 })
			helpers.assert_eq(report.collectors[8], { name = "developer", ms = 0 })
			report.collectors[1].ms = 99
			helpers.assert_eq(core.last_phase_a().collectors[1].ms, 2, "a copy is returned")

			w.cost = { paths = 6 }
			core.run()
			helpers.assert_eq(logged(w, "info"),
				{ "The synchronous diagnostics took 6.0 ms, over the 5 ms budget (slowest)." })
			helpers.assert_eq(w.slowest[2], 3)
			helpers.assert_eq(w.slowest[1][1], { name = "paths", ms = 6 })
			helpers.assert_eq(logged(w, "success")[2], "Diagnostics collected in 6.0 ms.")
		end)
	end)

	helpers.it("logs the fields the schema does not declare", function()
		with_core(function(core, w)
			w.undeclared = { "a.b", "c.d" }
			core.run()
			helpers.assert_eq(logged(w, "error"),
				{ "The diagnostics snapshot carries fields the schema does not declare: a.b, c.d." })
		end)
	end)
end)

helpers.describe("healthcheck core: a report without a page", function()
	helpers.it("completes the configuration then the local state for a report without a page", function()
		with_core(function(core, w)
			w.clock = 0
			w.cost = { versions = 1, input = 0.5 }
			local snapshot = core.run({ complete_local = true, configuration = "conf" })
			helpers.assert_true(w.configuration[1] == snapshot)
			helpers.assert_true(w.configuration[2].schema == w.schema)
			helpers.assert_eq(w.configuration[2].configuration, "conf")
			helpers.assert_eq(snapshot.sections.versions, { ergopti_version = "9.9" })
			helpers.assert_eq(snapshot.sections.permissions.items, { { id = "alpha" }, { id = "zeta" } })
			helpers.assert_eq(#snapshot.sections.developer.modules_ok, #ADAPTERS)
			helpers.assert_eq(snapshot.sections.developer.ring_lines, 3, "phase A facts are kept")
			helpers.assert_eq(snapshot.probes.local_state, { state = "ok", cleanup = "settled", ms = 2 })
			helpers.assert_eq(logged(w, "error"), {})
		end)
	end)

	helpers.it("rounds the local state duration down below one half", function()
		with_core(function(core, w)
			w.cost = { versions = 1.4 }
			local snapshot = core.run({ local_state = true })
			helpers.assert_eq(snapshot.probes.local_state.ms, 1)
			helpers.assert_nil(w.configuration, "the configuration is not asked for")
			helpers.assert_eq(snapshot.sections.versions, { ergopti_version = "9.9" })
		end)
	end)

	helpers.it("logs a configuration failure and a raising step, keeping the other facts", function()
		with_core(function(core, w)
			w.configuration_error = "bad file"
			w.raising = "input"
			local snapshot = core.run({ complete_local = true })
			helpers.assert_eq(snapshot.probes.local_state.state, "error")
			helpers.assert_eq(snapshot.sections.versions, { ergopti_version = "9.9" })
			helpers.assert_eq(logged(w, "error"), {
				"The configuration could not be collected: bad file.",
				"Local state step 2 raised: input exploded.",
			})
		end)
	end)
end)
