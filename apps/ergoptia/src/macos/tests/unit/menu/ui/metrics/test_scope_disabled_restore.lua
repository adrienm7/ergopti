--- tests/unit/menu/ui/metrics/test_scope_disabled_restore.lua

--- Putting back a disabled Metrics snapshot must not claim success while the
--- engine refuses to stop: it would still be collecting without consent.
local helpers = require("tests.helpers")

helpers.describe("Metrics scope: restoring a disabled snapshot", function()
	helpers.it("answers false and touches neither readout when the engine does not stop", function()
		helpers.with_fresh_modules({ "metrics.ui.menu.scope", "settings.ui.menu.scoped_preferences" }, function()
			package.loaded["settings.ui.menu.scoped_preferences"] = { new = function(ports) return ports end }
			local applied, stops, stopped = 0, 0, false
			local function readout()
				return { configuration_snapshot = function() return { running = false } end,
					apply_configuration = function() applied = applied + 1; return true end }
			end
			local ports = require("metrics.ui.menu.scope").new({ state = {},
				core = { configuration_snapshot = function() return { enabled = false } end,
					apply_configuration = function() return true end,
					stop = function() stops = stops + 1; return stopped end },
				menubar = readout(), widget = readout(),
				activation_pending = function() return false end })
			local snapshot = ports.runtime.capture()
			helpers.assert_eq(ports.runtime.restore(snapshot), false)
			helpers.assert_eq({ stops, applied }, { 1, 0 })
			stopped = true
			helpers.assert_eq(ports.runtime.restore(snapshot), true)
			helpers.assert_eq({ stops, applied }, { 2, 2 })
		end)
	end)
end)
