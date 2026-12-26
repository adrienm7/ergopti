--- tests/unit/metrics/settings/test_scope_log.lua

--- ==============================================================================
--- MODULE: Where A Statistics Restore Is Logged
--- DESCRIPTION:
--- A diagnostics report is searched by module name: a restore or a clear of the
--- statistics settings, refused or not, is filed under this one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local MODULE = "metrics.engine.scope"

helpers.describe("statistics settings scope: its log", function()
	helpers.it("scope-log: a refused request is filed under the scope's name", function()
		local owners = {}
		for _, name in ipairs({ "metrics.engine.keystats", "metrics.ui.wpm.widget", "metrics.ui.wpm.tray_readout" }) do
			owners[name] = { configuration_snapshot = function() return nil end,
				apply_configuration = function() return false end }
		end
		owners["settings.engine.paths"] = { config = function() return "/nonexistent/config.toml" end }
		World.with(owners, { MODULE, "settings.engine.scope.registry" }, function(lines)
			helpers.assert_eq(require(MODULE).apply("clear"), false)
			helpers.assert_contains(World.said(lines, "error"), "refused")
			local own = {}
			for _, line in ipairs(lines) do
				if line.text:find("Metrics scope", 1, true) then own[#own + 1] = line end
			end
			World.assert_tag(own, MODULE)
		end)
	end)
end)
