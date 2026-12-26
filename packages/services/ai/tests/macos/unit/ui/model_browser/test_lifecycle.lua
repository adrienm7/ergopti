--- tests/unit/ai/ui/model_browser/test_lifecycle.lua

--- ==============================================================================
--- MODULE: Model Browser Window Lifecycle
--- DESCRIPTION:
--- Pins the options the browser hands the WebView factory, the refusals of each
--- native step, construction rollback, the close and release contracts, and the
--- two deferred flushes.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_browser = require("tests.support.ai.ui.model_browser_fixture")

local ERR = "error|model_browser|"
local CREATION_FAILED = ERR .. "Model browser WebView creation failed."

helpers.describe("model browser window construction", function()
	helpers.it("hands the factory the shared page, geometry, title and window policy", function()
		with_browser(function(browser, h)
			helpers.assert_nil(browser.window())
			helpers.assert_eq(browser.is_open(), false)
			helpers.assert_eq(browser.open(h.context("a")), true)
			local options, controller = h.options[1], h.controllers[1]
			helpers.assert_eq(controller.name, "model_browser_bridge")
			helpers.assert_eq(h.html_dirs, { helpers.shared("ui/model_browser") .. "/" })
			helpers.assert_eq(h.geometry_ids, { "model_browser" })
			helpers.assert_true(options.frame == h.frames[1])
			helpers.assert_eq(options.frame, { w = 880, h = 560 })
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_eq(options.allow_new_windows, false)
			helpers.assert_eq(options.title, "model_browser.window_title")
			helpers.assert_eq(options.style_masks, { "titled", "closable", "miniaturizable", "resizable" })
			helpers.assert_eq(options.html_string, "<html>")
			helpers.assert_true(options.usercontent == controller)
			helpers.assert_true(browser.window() == h.views[1])
			helpers.assert_eq(browser.is_open(), true)
			helpers.assert_eq(h.logged("start|model_browser|Opening model browser (backend=mlx)…"), 1)
			helpers.assert_eq(h.logged("success|model_browser|Model browser created."), 1)
		end)
	end)

	helpers.it("owns the candidate once, only while it is the current one", function()
		with_browser(function(browser, h)
			local seen = {}
			h.show = function(options, new_view)
				local view = new_view(h)
				seen.before = options.is_current()
				seen.first = options.on_webview_created(view)
				seen.owned = options.is_current()
				seen.open_while_building = browser.is_open()
				seen.second = options.on_webview_created({})
				return view
			end
			helpers.assert_eq(browser.open(h.context("a")), true)
			helpers.assert_eq(seen, { before = false, first = true, owned = true,
				open_while_building = false, second = false })
			helpers.assert_true(browser.window() == h.views[1])
			helpers.assert_eq(browser.close(), true)
			helpers.assert_eq(h.options[1].is_current(), false)
		end)
	end)

	helpers.it("refuses a candidate whose controller was released during construction", function()
		with_browser(function(browser, h)
			local acquired
			h.show = function(options, new_view)
				browser.close()
				acquired = options.on_webview_created(new_view(h))
				return nil
			end
			helpers.assert_eq(browser.open(h.context("a")), false)
			helpers.assert_eq(acquired, false)
			helpers.assert_nil(browser.window())
		end)
	end)
end)

helpers.describe("model browser construction refusals", function()
	helpers.it("refuses a context that is not a table", function()
		with_browser(function(browser, h)
			helpers.assert_eq(browser.open(nil), false)
			helpers.assert_eq(h.logs, { ERR .. "M.open() requires a context table." })
			helpers.assert_eq(#h.controllers, 0)
		end)
	end)

	for _, kind in ipairs({ "nil", "raise" }) do
		helpers.it("stops when the native bridge cannot be created: " .. kind, function()
			with_browser(function(browser, h)
				h.new_controller = function()
					if kind == "raise" then error("no bridge") end
					return nil
				end
				helpers.assert_eq(browser.open(h.context("a")), false)
				helpers.assert_eq(#h.options, 0)
				helpers.assert_contains(h.logs[#h.logs], ERR .. "Failed to create the model browser bridge: ")
			end)
		end)
	end

	for _, kind in ipairs({ "other", "raise" }) do
		helpers.it("releases a controller whose callback binding fails: " .. kind, function()
			with_browser(function(browser, h)
				h.on_bind = function()
					if kind == "raise" then error("no bind") end
					return false
				end
				helpers.assert_eq(browser.open(h.context("a")), false)
				helpers.assert_eq(h.controllers[1].unbinds, 1)
				helpers.assert_eq(#h.options, 0)
				helpers.assert_contains(h.logs[#h.logs], ERR .. "Failed to bind the model browser bridge: ")
			end)
		end)
	end

	helpers.it("releases the controller when the manifest has no geometry", function()
		with_browser(function(browser, h)
			h.geometry = nil
			helpers.assert_eq(browser.open(h.context("a")), false)
			helpers.assert_eq(h.controllers[1].unbinds, 1)
			helpers.assert_eq(#h.options, 0)
			for _, line in ipairs(h.logs) do helpers.assert_eq(line:find("^error"), nil) end
		end)
	end)
end)

helpers.describe("model browser construction rollback", function()
	for _, kind in ipairs({ "raise", "nil", "stranger", "unowned", "closed" }) do
		helpers.it("rolls construction back: " .. kind, function()
			with_browser(function(browser, h)
				h.show = function(options, new_view)
					local view = new_view(h)
					if kind == "unowned" then return view end
					options.on_webview_created(view)
					if kind == "raise" then error("factory") end
					if kind == "nil" then return nil end
					if kind == "stranger" then return {} end
					options.on_close()
					return view
				end
				helpers.assert_eq(browser.open(h.context("a")), false)
				helpers.assert_eq(h.logged(CREATION_FAILED), 1)
				helpers.assert_eq(h.controllers[1].unbinds, 1)
				helpers.assert_nil(browser.window())
				helpers.assert_eq(h.views[1].deletes, (kind == "closed" or kind == "unowned") and 0 or 1)
				helpers.assert_eq(#h.deferred, 0, "no flush is armed for a refused window")
			end)
		end)
	end

	helpers.it("retains a candidate its rollback cannot delete", function()
		with_browser(function(browser, h)
			h.show = function(options, new_view)
				options.on_webview_created(new_view(h))
				return nil
			end
			h.on_delete = function() error("delete refused") end
			helpers.assert_eq(browser.open(h.context("a")), false)
			helpers.assert_eq(h.logged(ERR .. "Model browser construction rollback remains pending."), 1)
			helpers.assert_eq(h.controllers[1].unbinds, 0)
			helpers.assert_true(browser.window() == h.views[1])
			helpers.assert_eq(browser.is_open(), false)
		end)
	end)
end)

helpers.describe("model browser close and release", function()
	helpers.it("closes once and releases the callback exactly once", function()
		with_browser(function(browser, h)
			helpers.assert_eq(browser.close(), true)
			browser.open(h.context("a"))
			helpers.assert_eq(browser.close(), true)
			helpers.assert_eq(h.views[1].deletes, 1)
			helpers.assert_eq(h.controllers[1].unbinds, 1)
			helpers.assert_nil(browser.window())
			helpers.assert_eq(browser.is_open(), false)
			helpers.assert_eq(browser.refresh(), false)
			helpers.assert_eq(h.logged("info|model_browser|Model browser closed."), 1)
			helpers.assert_eq(browser.close(), true)
			helpers.assert_eq(h.controllers[1].unbinds, 1)
		end)
	end)

	for _, kind in ipairs({ "other", "raise" }) do
		helpers.it("keeps a controller whose release is refused: " .. kind, function()
			with_browser(function(browser, h)
				browser.open(h.context("a"))
				h.on_unbind = function()
					if kind == "raise" then error("unref") end
					return nil
				end
				helpers.assert_eq(browser.close(), false)
				helpers.assert_contains(h.logs[#h.logs - 1],
					ERR .. "Model browser callback release did not commit; exact controller retained: ")
				helpers.assert_eq(browser.open(h.context("b")), false)
				helpers.assert_eq(#h.controllers, 1)
				h.on_unbind = nil
				helpers.assert_eq(browser.open(h.context("c")), true)
				helpers.assert_eq(h.controllers[1].unbinds, 3)
				helpers.assert_eq(#h.controllers, 2)
			end)
		end)
	end

	helpers.it("refuses to open or close from inside a controller release", function()
		for _, with_window in ipairs({ true, false }) do
			with_browser(function(browser, h)
				local seen
				if not with_window then h.geometry = nil end
				h.on_unbind = function(controller)
					if not seen then
						seen = {}
						seen.open = browser.open(h.context("nested"))
						seen.close = browser.close()
					end
					return controller
				end
				if with_window then
					browser.open(h.context("a"))
					browser.close()
				else
					browser.open(h.context("a"))
				end
				helpers.assert_eq(seen, { open = false, close = false })
				helpers.assert_eq(#h.controllers, 1)
				helpers.assert_eq(h.controllers[1].unbinds, 1)
			end)
		end
	end)
end)

helpers.describe("model browser failed delete", function()
	helpers.it("keeps the window after a delete that raised, and says so", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			h.post("ready")
			h.on_delete = function()
				h.options[1].on_close()
				error("ambiguous")
			end
			helpers.assert_eq(browser.close(), false)
			helpers.assert_contains(h.logs[#h.logs],
				ERR .. "Model browser close did not commit; exact WebView retained: ")
			helpers.assert_true(browser.window() == h.views[1])
			helpers.assert_eq(browser.is_open(), false)
			helpers.assert_eq(browser.refresh(), false)
			helpers.assert_eq(browser.inject_progress({ percent = 1 }), false)
			helpers.assert_eq(browser.inject_install_progress({ percent = 1 }), false)
			h.on_delete = nil
			helpers.assert_eq(browser.close(), true)
			helpers.assert_eq(h.views[1].deletes, 2)
			helpers.assert_eq(h.controllers[1].unbinds, 2)
		end)
	end)
end)

helpers.describe("model browser native and user close", function()
	helpers.it("does not erase a successor opened while the delete was running", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			h.on_delete = function()
				h.on_delete = nil
				h.options[1].on_close()
				assert(browser.open(h.context("b")))
			end
			helpers.assert_eq(browser.close(), true)
			helpers.assert_true(browser.window() == h.views[2])
			helpers.assert_eq(browser.is_open(), true)
		end)
	end)

	helpers.it("releases on the user's close and ignores a retired window's notice", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			h.options[1].on_close()
			helpers.assert_nil(browser.window())
			helpers.assert_eq(h.controllers[1].unbinds, 1)
			helpers.assert_eq(h.views[1].deletes, 0)
			browser.open(h.context("b"))
			h.options[1].on_close()
			helpers.assert_true(browser.window() == h.views[2])
			helpers.assert_eq(browser.is_open(), true)
			helpers.assert_eq(h.controllers[2].unbinds, 0)
		end)
	end)

	helpers.it("queues again in a window that follows a ready one", function()
		for _, by_user in ipairs({ true, false }) do
			with_browser(function(browser, h)
				browser.open(h.context("a"))
				h.post("ready")
				if by_user then h.options[1].on_close() else browser.close() end
				browser.open(h.context("b"))
				helpers.assert_eq(browser.inject_progress({ percent = 3 }), true)
				helpers.assert_eq(h.views[2].scripts, {})
			end)
		end
	end)
end)

helpers.describe("model browser reuse", function()
	helpers.it("focuses and refreshes the open window, with a focus lease on it", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			h.post("ready")
			helpers.assert_eq(browser.open(h.context("b")), true)
			helpers.assert_eq(#h.options, 1)
			local focus = h.focus[1]
			helpers.assert_true(focus.view == h.views[1])
			helpers.assert_eq(focus.is_new, false)
			helpers.assert_eq(focus.lifecycle.is_current(), true)
			helpers.assert_eq(h.encoded[#h.encoded].backend, "b")
			helpers.assert_eq(h.logged(
				"info|model_browser|Model browser already open — bringing to front and refreshing."), 1)
			browser.open(h.context("c"))
			helpers.assert_eq(focus.lifecycle.is_current(), false, "a later open retires the lease")
			browser.close()
			helpers.assert_eq(h.focus[2].lifecycle.is_current(), false)
		end)
	end)

	helpers.it("reports a refused refresh of the open window", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			helpers.assert_eq(browser.open({ build_payload = function() return nil end }), false)
		end)
	end)

	helpers.it("reports failure when focusing closed the window", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			h.on_focus = function() browser.close() end
			local successor = h.context("b")
			helpers.assert_eq(browser.open(successor), false)
			helpers.assert_eq(successor.builds, 0)
		end)
	end)

	helpers.it("rebuilds after a window left uncommitted by a refused close", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			h.on_delete = function() error("no") end
			browser.close()
			h.on_delete = nil
			helpers.assert_eq(browser.open(h.context("b")), true)
			helpers.assert_eq(#h.views, 2)
			helpers.assert_eq(#h.focus, 0)
		end)
	end)
end)

helpers.describe("model browser deferred flushes", function()
	helpers.it("arms the safety flush and the navigation flush with their declared delays", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			local fallback = h.job("model_browser.ready_fallback")
			helpers.assert_eq(fallback.delay, 1.5)
			helpers.assert_eq(h.options[1].on_navigation("didStartProvisionalNavigation"), true)
			helpers.assert_nil(h.job("model_browser.navigation"))
			helpers.assert_eq(h.options[1].on_navigation("didFinishNavigation"), true)
			helpers.assert_eq(h.job("model_browser.navigation").delay, 0.15)
		end)
	end)

	helpers.it("flushes the queue then the catalogue after navigation", function()
		with_browser(function(browser, h)
			local context = h.context("a")
			browser.open(context)
			browser.inject_progress({ percent = 1 })
			h.options[1].on_navigation("didFinishNavigation")
			h.job("model_browser.navigation").run()
			helpers.assert_eq(h.views[1].scripts, { "injectProgress(J1)", "injectModels(J2)" })
			h.job("model_browser.navigation").run()
			helpers.assert_eq(h.views[1].scripts[3], "injectModels(J3)", "a later load is repainted")
			h.job("model_browser.ready_fallback").run()
			helpers.assert_eq(context.builds, 2, "the fallback is moot once ready")
		end)
	end)

	helpers.it("ignores both jobs of a window that is gone", function()
		with_browser(function(browser, h)
			local context = h.context("a")
			browser.open(context)
			h.options[1].on_navigation("didFinishNavigation")
			browser.close()
			h.job("model_browser.navigation").run()
			h.job("model_browser.ready_fallback").run()
			helpers.assert_eq(context.builds, 0)
			helpers.assert_eq(h.views[1].scripts, {})
		end)
	end)

	for _, label in ipairs({ "model_browser.navigation", "model_browser.ready_fallback", "ready" }) do
		helpers.it("does not inject twice when a queued script reopens: " .. label, function()
			with_browser(function(browser, h)
				local successor = h.context("b")
				browser.open(h.context("a"))
				browser.inject_progress({ percent = 1 })
				h.options[1].on_navigation("didFinishNavigation")
				h.on_script = function(view)
					h.on_script = nil
					browser.open(successor)
					return view
				end
				if label == "ready" then h.post("ready") else h.job(label).run() end
				helpers.assert_eq(successor.builds, 1)
			end)
		end)
	end
end)
