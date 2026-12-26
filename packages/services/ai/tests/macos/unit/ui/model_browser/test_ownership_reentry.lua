--- tests/unit/ai/ui/model_browser/test_ownership_reentry.lua

--- ==============================================================================
--- MODULE: Model Browser Ownership Under Re-entry
--- DESCRIPTION:
--- A window or bridge retired while it is being built is never reported open, a
--- refused delete never takes the bridge back from a successor, and nothing is
--- built for a window that is not committed.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_browser = require("tests.support.ai.ui.model_browser_fixture")

helpers.describe("model browser retired during its construction", function()
	helpers.it("is not reported open once a close deleted the candidate", function()
		with_browser(function(browser, h)
			h.show = function(options, new_view)
				local view = new_view(h)
				options.on_webview_created(view)
				browser.close()
				return view
			end
			helpers.assert_eq(browser.open(h.context("a")), false)
			helpers.assert_eq(browser.is_open(), false)
			helpers.assert_nil(browser.window())
			helpers.assert_eq(h.views[1].deletes, 1)
		end)
	end)

	helpers.it("is refused when the close notice precedes a candidate the bridge still admits", function()
		with_browser(function(browser, h)
			-- A refused release leaves the bridge owned, so the late candidate is accepted
			h.on_unbind = function() return nil end
			h.show = function(options, new_view)
				local view = new_view(h)
				options.on_close()
				options.on_webview_created(view)
				return view
			end
			helpers.assert_eq(browser.open(h.context("a")), false)
			helpers.assert_eq(browser.is_open(), false)
		end)
	end)

	helpers.it("never takes back a bridge released while it was being bound", function()
		with_browser(function(browser, h)
			h.on_bind = function(controller)
				h.on_bind = nil
				browser.close()
				return controller
			end
			helpers.assert_eq(browser.open(h.context("a")), false)
			helpers.assert_eq(browser.is_open(), false)
			helpers.assert_eq(h.controllers[1].unbinds, 1)
		end)
	end)
end)

helpers.describe("model browser after a refused delete", function()
	helpers.it("leaves the bridge of a successor opened before the delete raised", function()
		with_browser(function(browser, h)
			assert(browser.open(h.context("a")))
			local successor = h.context("b")
			h.on_delete = function()
				h.on_delete = nil
				h.options[1].on_close()
				assert(browser.open(successor))
				error("raised after the successor")
			end
			helpers.assert_eq(browser.close(), false)
			h.post("ready")
			helpers.assert_eq(successor.builds, 1, "the successor's page is still heard")
			helpers.assert_eq(browser.close(), true)
			helpers.assert_eq(h.controllers[2].unbinds, 1)
		end)
	end)

	helpers.it("builds no catalogue when asked to refresh the retained window", function()
		with_browser(function(browser, h)
			local context = h.context("a")
			assert(browser.open(context))
			h.post("ready")
			h.on_delete = function() error("delete refused") end
			assert(browser.close() == false)
			helpers.assert_eq(browser.refresh(), false)
			helpers.assert_eq(context.builds, 1)
		end)
	end)

	helpers.it("says nothing when refreshed without any window", function()
		with_browser(function(browser, h)
			helpers.assert_eq(browser.refresh(), false)
			helpers.assert_eq(h.logs, {})
		end)
	end)
end)
