--- tests/unit/diagnostics/ui/healthcheck/core/test_core_closing.lua

--- ==============================================================================
--- MODULE: Healthcheck Core Window Closing (macOS)
--- DESCRIPTION:
--- The window life cycle: closing, retained deletions, native closes and the
--- strings handed to the page.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.healthcheck_core_fixture")

local with_core = Fixture.with_core
local logged = Fixture.logged
local has_log = Fixture.has_log
local post = Fixture.post
local native_count = Fixture.native_count





-- =====================================
-- =====================================
-- ======= 1/ Closing the Window =======
-- =====================================
-- =====================================

helpers.describe("healthcheck core: closing the window", function()
	helpers.it("answers true with no window", function()
		with_core(function(core, w)
			helpers.assert_nil(core.window())
			helpers.assert_eq(core.close_window(), true)
			helpers.assert_eq(#w.native, 0)
		end)
	end)

	helpers.it("deletes the window, releases the handler and cancels the probes", function()
		with_core(function(core, w)
			core.show_window()
			post(w, "ready")
			local lifecycle = w.focused[3]
			helpers.assert_eq(core.close_window(), true)
			helpers.assert_nil(core.window())
			helpers.assert_eq(native_count(w, "delete"), 1)
			helpers.assert_eq(w.controller.released, 1)
			helpers.assert_eq(w.probes[1].cancelled, 1)
			helpers.assert_eq(lifecycle.is_current(), false)
			helpers.assert_eq(logged(w, "error"), {})
		end)
	end)

	helpers.it("closes each successive window, not only the first", function()
		with_core(function(core, w)
			for round = 1, 2 do
				core.show_window()
				helpers.assert_eq(core.close_window(), true)
				helpers.assert_nil(core.window())
				helpers.assert_eq(native_count(w, "delete"), round)
			end
		end)
	end)

	helpers.it("takes no page message while a never presented window is being deleted", function()
		with_core(function(core, w)
			w.html_mode = "false"
			w.delete = function(view)
				post(w, "ready")
				setmetatable(view, nil)
			end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_eq(#w.scripts, 0)
		end)
	end)

	helpers.it("cancels the pending action of the window it closes", function()
		with_core(function(core, w)
			core.show_window()
			post(w, { action = "open_path" })
			core.close_window()
			helpers.assert_eq(w.performed[1].cancelled, 1)
		end)
	end)

	helpers.it("logs a handler that cannot be released and still closes", function()
		with_core(function(core, w)
			core.show_window()
			w.release_error = true
			helpers.assert_eq(core.close_window(), true)
			helpers.assert_nil(core.window())
			helpers.assert_eq(logged(w, "error"),
				{ "The diagnostics message handler could not be released: release refused." })
		end)
	end)
end)

helpers.describe("healthcheck core: retained windows", function()
	helpers.it("treats a deletion that consumed the window as committed even when it raised", function()
		with_core(function(core, w)
			core.show_window()
			w.delete = function(view) setmetatable(view, nil); error("late failure", 0) end
			helpers.assert_eq(core.close_window(), true)
			helpers.assert_nil(core.window())
		end)
		with_core(function(core, w)
			core.show_window()
			w.delete = function(view) setmetatable(view, nil); return false end
			helpers.assert_eq(core.close_window(), true)
		end)
	end)

	helpers.it("retains a window whose deletion raised, then accepts its native disappearance", function()
		with_core(function(core, w)
			core.show_window()
			local view = w.view
			local handler = w.controller.callback
			local lifecycle = w.focused[3]
			w.delete = function() error("refused", 0) end
			helpers.assert_eq(core.close_window(), false)
			helpers.assert_true(core.window() == view)
			helpers.assert_true(has_log(w, "error", "Healthcheck toggle close did not commit; exact WebView retained: "))
			helpers.assert_eq(lifecycle.is_current(), false, "focus is revoked for good")
			handler({ body = "ready" })
			helpers.assert_eq(#w.scripts, 0, "a window awaiting deletion takes no message")
			helpers.assert_eq(core.close_window(), false, "a pending native delete is not repeated")
			helpers.assert_eq(native_count(w, "delete"), 1)
			setmetatable(view, nil)
			helpers.assert_eq(core.close_window(), true)
			helpers.assert_nil(core.window())
			helpers.assert_eq(native_count(w, "delete"), 1, "a consumed window is not deleted again")
		end)
	end)

	helpers.it("retries the deletion of a window that was never presented", function()
		with_core(function(core, w)
			w.policy = "stuck"
			w.delete = function() return false end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_true(core.window() == w.view)
			w.delete = nil
			helpers.assert_eq(core.close_window(), true)
			helpers.assert_eq(native_count(w, "delete"), 2)
		end)
	end)

	helpers.it("refuses a window without a delete method", function()
		with_core(function(core, w)
			core.show_window()
			w.view.delete = "gone"
			helpers.assert_eq(core.close_window(), false)
			helpers.assert_true(core.window() == w.view)
			helpers.assert_true(has_log(w, "error",
				"Healthcheck toggle close refused; owned WebView has no delete method."))
		end)
	end)

	helpers.it("refuses a reentrant close while the deletion runs", function()
		with_core(function(core, w)
			core.show_window()
			local inner
			local handler = w.controller.callback
			w.delete = function(view)
				inner = core.close_window()
				handler({ body = "ready" })
				w.closed_natively()
				helpers.assert_true(core.window() == view, "the native callback waits for the owner")
				setmetatable(view, nil)
			end
			helpers.assert_eq(core.close_window(), true)
			helpers.assert_eq(inner, false)
			helpers.assert_eq(#w.scripts, 0)
			helpers.assert_eq(w.controller.released, 1)
		end)
	end)
end)

helpers.describe("healthcheck core: native closes and strings", function()
	helpers.it("retires the session on a native close, once, and ignores a stale one", function()
		with_core(function(core, w)
			core.show_window()
			local stale, stale_controller = w.closed_natively, w.controller
			stale()
			helpers.assert_nil(core.window())
			helpers.assert_eq(stale_controller.released, 1)
			helpers.assert_true(has_log(w, "debug", "Window closing callback received."))
			core.show_window()
			stale()
			helpers.assert_true(core.window() == w.view, "the replacement survives a stale callback")
			helpers.assert_eq(w.controller.released, 0)
			helpers.assert_eq(native_count(w, "delete"), 0)
		end)
	end)

	helpers.it("hands the page its strings only once its navigation finished", function()
		with_core(function(core, w)
			core.show_window()
			w.navigate("didStartProvisionalNavigation")
			helpers.assert_eq(#w.scripts, 0)
			w.navigate("didFinishNavigation")
			helpers.assert_eq(w.scripts, { "if(window.i18n_apply){window.i18n_apply(J1);}" })
			helpers.assert_eq(w.encoded[1], { key = "value" })
			local stale = w.navigate
			core.close_window()
			stale("didFinishNavigation")
			helpers.assert_eq(#w.scripts, 1)
		end)
	end)

	helpers.it("logs strings that cannot be read, encoded or delivered", function()
		for _, case in ipairs({
			{ "catalogue_error", true, "The diagnostics page's strings could not be read: no strings." },
			{ "catalogue", "text", "The diagnostics page's strings could not be read: text." },
			{ "encode_error", true, "The diagnostics page's strings could not be encoded: cycle." },
			{ "evaluate_error", true, "The diagnostics page's strings were refused: no page." },
		}) do
			with_core(function(core, w)
				core.show_window()
				w[case[1]] = case[2]
				w.navigate("didFinishNavigation")
				helpers.assert_eq(#w.scripts, 0)
				helpers.assert_eq(logged(w, "error"), { case[3] })
			end)
		end
	end)
end)
