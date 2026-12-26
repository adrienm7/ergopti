--- tests/unit/diagnostics/ui/test_diagnostics_log_tags.lua

--- ==============================================================================
--- MODULE: Diagnostics UI Log Tags (macOS)
--- DESCRIPTION:
--- Each diagnostics window and command logs under its own tag, the name a
--- field log is searched by, and a shortcut that binds says nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "core.logger.engine.logger", "core.i18n.engine.i18n", "core.ui.ui.builder",
	"diagnostics.ui.field_check.field_report_window", "diagnostics.ui.log_export",
	"diagnostics.ui.healthcheck.report", "diagnostics.ui.report_shortcut", "platform.input.hotkey_registrar",
	"hotstrings.adapters.front_application", "diagnostics.engine.report_shortcut" }

--- Runs `body` with a logger recording the level and tag of every line.
--- @param body function(lines)
local function with_tags(body)
	helpers.with_fresh_modules(OWNED, function()
		local lines = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "start", "warn", "error", "info" }) do
			logger[level] = function(tag) lines[#lines + 1] = level .. "|" .. tostring(tag) end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		body(lines)
	end)
end

--- Starts the report shortcut over a front application that is our own.
--- @param refusal string|nil Why the registrar refuses the chord.
local function start_shortcut(refusal)
	package.loaded["platform.input.hotkey_registrar"] = {
		bind = function()
			if refusal then return nil, refusal end
			return "handle"
		end,
		unbind = function() return true end,
	}
	package.loaded["hotstrings.adapters.front_application"] = {}
	require("diagnostics.ui.report_shortcut").start(function() end, {
		own_bundle = "own",
		watch = function() return { stop = function() end } end,
		frontmost = function() return true, "own" end,
		now = function() return 0 end,
		repeat_ms = 100,
	})
end

helpers.describe("diagnostics UI log tags", function()
	helpers.it("tags the field report window's lines", function()
		with_tags(function(lines)
			package.loaded["core.ui.ui.builder"] = { get_app_geometry = function() return nil end }
			local previous_hs = _G.hs
			local window = helpers.load_with_stubs("diagnostics.ui.field_check.field_report_window")
			local opened = window.open({ bind = function() end })
			_G.hs = previous_hs
			helpers.assert_eq(opened, false)
			helpers.assert_eq(lines, { "start|diagnostics.ui.field_check.field_report_window",
				"error|diagnostics.ui.field_check.field_report_window" })
		end)
	end)

	helpers.it("tags the log export's lines", function()
		with_tags(function(lines)
			local export = require("diagnostics.ui.log_export")
			export.export({
				files = function() return {} end,
				logs_dir = function() error("no folder") end,
				notify = function() end,
			})
			helpers.assert_eq(lines, { "start|diagnostics.ui.log_export", "error|diagnostics.ui.log_export" })
		end)
	end)

	helpers.it("tags the healthcheck report's lines", function()
		with_tags(function(lines)
			local previous_hs = _G.hs
			local report = helpers.load_with_stubs("diagnostics.ui.healthcheck.report")
			local asked = report.alert_window_unavailable("healthcheck", "body", nil, {
				alert = function() return "common.close" end,
			})
			_G.hs = previous_hs
			helpers.assert_eq(asked, false)
			helpers.assert_eq(lines, { "warn|diagnostics.engine.healthcheck.report" })
		end)
	end)

	helpers.it("tags the shortcut's refusal", function()
		with_tags(function(lines)
			start_shortcut("taken")
			helpers.assert_eq(lines, { "warn|report_shortcut" })
		end)
	end)

	helpers.it("warns of nothing when the shortcut binds", function()
		with_tags(function(lines)
			start_shortcut(nil)
			helpers.assert_eq(lines, {})
		end)
	end)
end)
