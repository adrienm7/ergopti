--- tests/unit/ai/ui/model_browser/test_release_reentry.lua

--- ==============================================================================
--- MODULE: Model Browser Release Re-entry
--- DESCRIPTION:
--- While the native controller is being released, neither an opening nor a
--- closing starts a second release, and a catalogue without an installation
--- probe lists every model as absent.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_browser = require("tests.support.ai.ui.model_browser_fixture")

helpers.describe("model browser controller release", function()
	helpers.it("refuses an opening and a closing made while releasing", function()
		with_browser(function(browser, h)
			helpers.assert_eq(browser.open(h.context("a")), true)
			local inner = {}
			h.on_unbind = function(controller)
				h.on_unbind = nil
				inner.open = browser.open(h.context("b"))
				inner.close = browser.close()
				return controller
			end
			helpers.assert_eq(browser.close(), true)
			helpers.assert_eq(inner, { open = false, close = false })
			helpers.assert_eq(h.controllers[1].unbinds, 1)
			helpers.assert_eq(#h.controllers, 1)
		end)
	end)
end)

helpers.describe("model browser catalogue without an installation probe", function()
	helpers.it("is still injected", function()
		for _, manager in ipairs({ false, {} }) do
			with_browser(function(browser, h)
				local presets = { { families = { { models = {
					{ name = "tiny", urls = { mlx = "https://example.invalid/tiny" } },
				} } } } }
				helpers.assert_eq(browser.open({ active_backend = "mlx", presets = presets,
					models_mgr = manager or nil }), true)
				h.post("ready")
				helpers.assert_eq(#h.encoded, 1)
				helpers.assert_eq(h.encoded[1].models[1] and h.encoded[1].models[1].installed, false)
			end)
		end
	end)
end)
