--- _shared/tests/lua/diagnostics/report_shortcut_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut Behaviour
--- DESCRIPTION:
--- The repeat window's exact edge, the refused port sets and the two log lines
--- of the shared Ctrl+Shift+R handler.
--- ==============================================================================

return function(helpers)
	local MODULE = "diagnostics.engine.report_shortcut"
	local SHIM = "core.logger.engine.shim"

	--- Loads the handler's module against a recording logger.
	local function load_with_logger()
		local saved_shim, saved_module = package.loaded[SHIM], package.loaded[MODULE]
		local logged = {}
		package.loaded[SHIM] = {
			info = function(tag, fmt, ...) logged[#logged + 1] = { "info", tag, string.format(fmt, ...) } end,
			error = function(tag, fmt, ...) logged[#logged + 1] = { "error", tag, string.format(fmt, ...) } end,
		}
		package.loaded[MODULE] = nil
		local ok, module = pcall(require, MODULE)
		package.loaded[SHIM], package.loaded[MODULE] = saved_shim, saved_module
		if not ok then error(module, 0) end
		return module, logged
	end

	helpers.describe("report shortcut: behaviour", function()
		helpers.it("refuses each incomplete port set", function()
			local Shortcut = load_with_logger()
			local function now() return 0 end
			local bad = {
				false,
				{ repeat_ms = 1, report = now },
				{ now = now, repeat_ms = 1 },
				{ now = now, report = now },
				{ now = now, report = now, repeat_ms = "5" },
				{ now = now, report = now, repeat_ms = 0 },
				{ now = now, report = now, repeat_ms = -1 },
			}
			for _, ports in ipairs(bad) do
				local err = helpers.assert_throws(function() Shortcut.new(ports or nil) end)
				helpers.assert_contains(tostring(err), "the bug report shortcut needs its ports")
			end
		end)

		helpers.it("accepts a press at exactly the window, measured from the last accepted one", function()
			local Shortcut = load_with_logger()
			local clock, reports = 100, 0
			local press = Shortcut.new({ now = function() return clock end, repeat_ms = 50,
				report = function() reports = reports + 1 end })
			helpers.assert_eq(press(), true)
			clock = 149
			helpers.assert_eq(press(), false)
			clock = 150
			helpers.assert_eq(press(), true, "an ignored repetition does not extend the window")
			helpers.assert_eq(reports, 2)
		end)

		helpers.it("logs the request once per accepted press and the failure of a report", function()
			local Shortcut, logged = load_with_logger()
			local clock = 0
			local press = Shortcut.new({ now = function() return clock end, repeat_ms = 10,
				report = function() error("no browser", 0) end })
			helpers.assert_eq(press(), false)
			helpers.assert_eq(press(), false)
			helpers.assert_eq(logged, {
				{ "info", "diagnostics.report_shortcut",
					"Bug report requested by the shortcut of the application's own windows." },
				{ "error", "diagnostics.report_shortcut", "The bug report could not start: no browser." },
			})
		end)
	end)
end
