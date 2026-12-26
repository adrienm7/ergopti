--- tests/unit/ai/ui/menu/panels/test_local_server_admissions.lua

--- ==============================================================================
--- MODULE: Local Server Panel Admissions
--- DESCRIPTION:
--- A model is chosen only while the server still serves it, a selection needs no
--- listener, a fix offered for a server that is gone does nothing, and nothing is
--- reported as failed when it went through.
--- ==============================================================================

local helpers = require("tests.helpers")
local lib = require("tests.support.ai.ui.local_server_world")

helpers.describe("Local server model admission", function()
	helpers.it("refuses a model the server does not serve", function()
		lib.run(function(w)
			w.panel.rows(w.ctx)
			local row = w.server_row()
			helpers.assert_true(row ~= nil)
			w.verdicts.lm = lib.verdict("up", { "m1", "m2" })
			helpers.assert_eq(w.panel.select_model(w.ctx, "lm", "absent", nil, {
				generation = w.generation, target = w.targets.lm, verdict = w.verdicts.lm, models = { "m1", "m2" },
			}), false)
			helpers.assert_eq(#w.applies, 0)
		end)
	end)

	helpers.it("accepts a served model and applies it without anyone listening", function()
		lib.run(function(w)
			helpers.assert_eq(w.panel.select_model(w.ctx, "lm", "m2"), true)
			w.entries.lm = { model = "m2" }
			w.active = w.entries.lm
			w.applies[1].done(true)
			helpers.assert_eq(w.ctx.state.llm_backend, "api")
			helpers.assert_eq(lib.logged(w, "error"), "")
		end)
	end)

	helpers.it("drops the admission of a model the server stopped listing", function()
		lib.run(function(w)
			local verdict = w.verdicts.lm
			helpers.assert_eq(w.panel.select_model(w.ctx, "lm", "m2", nil, {
				generation = w.generation, target = w.targets.lm, verdict = verdict, models = { "m1", "m2" },
			}), true)
			helpers.assert_eq(w.applies[1].admission(), true)
			verdict.models = { "m1" }
			helpers.assert_eq(w.applies[1].admission(), false)
		end)
	end)

	helpers.it("reports nothing when a notice, a search and its redraw go through", function()
		lib.run(function(w)
			w.panel.rows(w.ctx)
			w.panel.rescan(w.ctx)
			w.scans[#w.scans](true)
			w.paused = true
			w.panel.rescan(w.ctx)
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(#w.notices, 1)
			helpers.assert_eq(lib.logged(w, "error"), "")
		end)
	end)

	helpers.it("asks an empty address when the server has none", function()
		lib.run(function(w)
			w.targets.lm.base_url = nil
			w.answers = { false }
			w.panel.prompt_address(w.ctx, "lm")
			helpers.assert_eq(w.dialogs[1].default, "")
		end)
	end)
end)
