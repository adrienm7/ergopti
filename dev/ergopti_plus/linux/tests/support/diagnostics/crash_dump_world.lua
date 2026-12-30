--- tests/support/diagnostics/crash_dump_world.lua

--- ==============================================================================
--- MODULE: One Crash Dump Over Doubles (Linux)
--- DESCRIPTION:
--- Runs the Linux crash reporter once over an accepting sink, writer and folder
--- and hands back the bytes it wrote.
--- ==============================================================================

local Doubles = require("tests.support.diagnostics.module_doubles")

local MODULE = "diagnostics.engine.reports.crash_reporter"

--- @param issues function The logger's session_issues answer.
--- @param context table|nil The caller's crash context.
--- @return string written The report document.
return function(issues, context)
	local logger = Doubles.logger()
	logger.session_issues = issues
	logger.ring_buffer_snapshot = function() return {} end
	local parts = {}
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.process.engine.system_commands"] = { path = function(name) return "/bin/" .. name end },
		["core.logger.engine.sink"] = {
			capture_redactor = function()
				return function(text) return text end, function() return true end
			end,
			crash_reports_dir = function() return "/logs/crash_reports" end,
		},
		["core.fs.engine.regular_file_writer"] = { open = function()
			local file = { write = function(_, text) parts[#parts + 1] = text; return true end,
				close = function() return true end }
			return file, nil, nil, nil, function() return true end
		end },
		["core.fs.engine.native_directory"] = { entries = function() return {} end },
		["core.i18n.engine.i18n"] = { get = function(key) return key end },
		["platform.system.notifier"] = { send = function() end },
	}, { MODULE }, function()
		local execute = os.execute
		os.execute = function() return true end
		local ok, err = pcall(require(MODULE).dump, "engine", "boom", context)
		os.execute = execute
		if not ok then error(err, 0) end
	end)
	return parts[1]
end
