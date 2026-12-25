--- tests/unit/diagnostics/ui/healthcheck/core/test_core_reentrancy_edges.lua

--- ==============================================================================
--- MODULE: Diagnostics Window Reentrancy (macOS)
--- DESCRIPTION:
--- A window closed while it loads is not deleted again, a close cannot reenter
--- itself, a window on its way out neither receives nor obeys anything, and
--- what the report says when a screen, a collector or a close fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.healthcheck_core_fixture")

local with_core, with_window, post = Fixture.with_core, Fixture.with_window, Fixture.post

helpers.describe("diagnostics window: closing and reentry", function()
	helpers.it("does not delete a window the user closed while it was loading", function()
		with_core(function(core, w)
			local new = hs.webview.new
			hs.webview.new = function(...)
				local view = new(...)
				view.html = function()
					w.closed_natively()
					error("load refused", 0)
				end
				return view
			end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_eq(Fixture.native_count(w, "delete"), 0)
		end)
	end)

	helpers.it("refuses a close asked while the same close is deleting", function()
		with_window(function(core, w)
			local inner
			w.delete = function(view)
				inner = core.close_window()
				setmetatable(view, nil)
			end
			helpers.assert_eq(core.close_window(), true)
			helpers.assert_eq(inner, false)
			helpers.assert_eq(Fixture.native_count(w, "delete"), 1)
		end)
	end)

	helpers.it("ignores the page of a window that refused to close", function()
		with_window(function(core, w)
			w.delete = function() return false end
			core.close_window()
			post(w, { action = "open_path" })
			helpers.assert_nil(w.validated)
		end)
	end)

	helpers.it("sends no failure to the window the failing action had already closed", function()
		with_window(function(core, w)
			w.on_refresh = function()
				core.close_window()
				error("late failure", 0)
			end
			post(w, { action = "open_path" })
			helpers.assert_eq(#w.scripts, 0)
			helpers.assert_true(Fixture.has_log(w, "error", "late failure"))
		end)
	end)
end)

helpers.describe("diagnostics window: what a failure leaves behind", function()
	helpers.it("centres the window on a default screen when none answers", function()
		with_core(function(core, w)
			w.screen, w.geometry = "nil", { width = 861, height = 721 }
			helpers.assert_eq(core.show_window(), true)
			helpers.assert_eq(w.view.frame, { x = 289, y = 89, w = 861, h = 721 })
		end)
	end)

	helpers.it("names the rollback when a half-opened window cannot be deleted", function()
		with_core(function(core, w)
			w.html_mode = "false"
			w.delete = function() return false end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_true(Fixture.has_log(w, "error", "Healthcheck open-failure rollback did not commit"))
		end)
	end)

	helpers.it("names the platform coverage collector when it raises", function()
		with_core(function(core, w)
			w.raising = "platform_coverage"
			core.run()
			helpers.assert_true(Fixture.has_log(w, "error", "Diagnostics collector 'platform_coverage' raised"))
		end)
	end)

	helpers.it("measures the local state probe from its own start", function()
		with_core(function(core, w)
			w.clock, w.cost.versions = 5e6, 3
			local snapshot = core.run({ complete_local = true })
			helpers.assert_eq(snapshot.probes.local_state.ms, 3)
		end)
	end)
end)
