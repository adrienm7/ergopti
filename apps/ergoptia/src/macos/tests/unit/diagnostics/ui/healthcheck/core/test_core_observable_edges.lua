--- tests/unit/diagnostics/ui/healthcheck/core/test_core_observable_edges.lua

--- ==============================================================================
--- MODULE: Diagnostics Window Observable Edges (macOS)
--- DESCRIPTION:
--- The measured time of the local steps, the collectors a slow collection
--- names, the frame used without a screen, and an error log that stays quiet
--- when what it reports did not happen.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.healthcheck_core_fixture")

local with_core, with_window, post = Fixture.with_core, Fixture.with_window, Fixture.post
local logged, has_log = Fixture.logged, Fixture.has_log

helpers.describe("healthcheck core: what a collection measures", function()
	helpers.it("measures the local steps and marks a raising one", function()
		with_core(function(core, w)
			w.cost.versions = 5
			local snapshot = core.run({ local_state = true })
			helpers.assert_eq({ snapshot.probes.local_state.state, snapshot.probes.local_state.ms }, { "ok", 5 })
			w.raising = "versions"
			helpers.assert_eq(core.run({ local_state = true }).probes.local_state.state, "error")
		end)
	end)

	helpers.it("times the feature and AI collectors under their own names", function()
		with_core(function(core, w)
			w.schema.phase_a_budget_ms = 1
			w.cost.features, w.cost.ai = 30, 20
			core.run()
			local spent = {}
			for _, timing in ipairs(w.slowest[1]) do spent[timing.name] = timing.ms end
			helpers.assert_eq({ spent.features, spent.ai }, { 30, 20 })
		end)
	end)

	helpers.it("reports a single undeclared field", function()
		with_core(function(core, w)
			w.undeclared = { "sections.x" }
			core.run()
			helpers.assert_true(has_log(w, "error", "schema does not declare: sections.x."))
		end)
	end)
end)

helpers.describe("healthcheck core: what opening does without its usual ports", function()
	helpers.it("ignores a menu state that is no table and centres on a default screen", function()
		with_core(function(core, w)
			w.screen = "nil"
			helpers.assert_eq(core.show_window({ state = "not a state" }), true)
			helpers.assert_nil(w.collected.features[1])
			helpers.assert_eq(w.view.frame.x, math.floor((1440 - w.view.frame.w) / 2))
			helpers.assert_eq(w.view.frame.y, math.floor((900 - w.view.frame.h) / 2))
		end)
	end)

	helpers.it("logs no failure after a windowless delivery or a shown alert", function()
		with_core(function(core, w)
			w.cleanup_pending = true
			w.deliver_result = true
			core.show_window()
			helpers.assert_eq(logged(w, "error"), {})
			w.deliver_result = false
			core.show_window()
			helpers.assert_true(w.alert ~= nil)
			helpers.assert_eq(logged(w, "error"), {})
		end)
	end)

	helpers.it("logs no refusal for strings the page accepted", function()
		with_window(function(_, w)
			w.navigate("didFinishNavigation")
			post(w, "ready")
			helpers.assert_eq(logged(w, "error"), {})
		end)
	end)
end)
