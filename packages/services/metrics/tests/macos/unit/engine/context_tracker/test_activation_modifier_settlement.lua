--- tests/unit/metrics/engine/context_tracker/test_activation_modifier_settlement.lua

--- ==============================================================================
--- MODULE: App Switch: The Secure Verdict Reaches The Modifier Owner
--- DESCRIPTION:
--- A switch to a password manager whose window dies while it is read still hands
--- the fresh secure verdict to the modifier settlement owner.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("activation modifier settlement", function()
	helpers.it("settles held modifiers against the verdict of the app just activated", function()
		helpers.with_stub_scope({ "metrics.engine.context_tracker", "platform.focus.secure_field_detector" }, function()
			local app = {
				name = function() return "1Password" end,
				bundleID = function() return "test.vault" end,
				path = function() return "/Vault.app" end,
				pid = function() return 42 end,
			}
			local tracker = helpers.load_with_stubs("metrics.engine.context_tracker", {
				timer = { absoluteTime = function() return 1000000000 end },
				application = { watcher = { activated = 1 }, frontmostApplication = function() return app end },
				window = { focusedWindow = function()
					return { title = function() error("window destroyed") end }
				end },
			})
			local state = { is_enabled = true, is_secure_field = false, disabled_apps = {}, buffer_events = {} }
			local settled = {}
			helpers.assert_eq(tracker.init(state, { flush_buffer = function() return true end },
				function() return false end,
				function() settled[#settled + 1] = state.is_secure_field; return true end), true)
			local ok, failure = pcall(tracker.app_watcher_cb, "1Password", 1, app)
			helpers.assert_eq(ok, false, "the dead window is not swallowed")
			helpers.assert_true(tostring(failure):find("window destroyed", 1, true) ~= nil, tostring(failure))
			helpers.assert_eq(state.is_secure_field, true, "a password manager is a secure context")
			helpers.assert_eq(settled, { true })
		end)
	end)
end)
