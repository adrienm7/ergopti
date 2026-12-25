--- tests/support/layouts/adapters/input_source_switch_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for the input source switch
--- DESCRIPTION:
--- A port whose commands stay pending until a case answers them, so a case
--- decides which reading finishes first, twice, late or never; and a load of
--- the module whose warnings and errors are counted.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULE = "layouts.adapters.input_source_switch"
local KDE = "gdbus call --session --dest org.kde.keyboard --object-path /Layouts --method org.kde.KeyboardLayouts."

-- The commands each desktop is read with, by their role.
M.READS = {
	gnome = { "gsettings get org.gnome.desktop.input-sources sources", "gsettings get org.gnome.desktop.input-sources mru-sources" },
	kde = { KDE .. "getLayoutsList", KDE .. "getLayout" },
	x11 = { "setxkbmap -query" },
}

--- Builds a port that records commands and answers only when told to.
--- @param backend string|nil
--- @param kxkbrc any What kde_config answers.
--- @return table port, table pending Array of { line, done }.
function M.manual_port(backend, kxkbrc)
	local pending = {}
	return {
		backend = function() return backend end,
		kde_config = function() return kxkbrc end,
		run = function(program, args, on_done)
			pending[#pending + 1] = { line = program .. " " .. table.concat(args, " "), done = on_done }
			return true
		end,
	}, pending
end

--- A successful command result.
--- @param text string|nil
--- @return table
function M.printed(text) return { ok = true, stdout = text } end

--- Loads the module over a logger that counts what users would be told.
--- @return table module, table counts { warn, error }
function M.load_logged()
	local counts = { warn = 0, error = 0 }
	local logger = helpers.make_logger_stub()
	for level in pairs(counts) do
		logger[level] = function() counts[level] = counts[level] + 1 end
	end
	return helpers.load_module_with_dependency(MODULE, "core.logger.engine.shim", logger), counts
end

--- Collects the arguments of every call it receives.
--- @return function record, table calls
function M.recorder()
	local calls = {}
	return function(...) calls[#calls + 1] = { n = select("#", ...), ... } end, calls
end

return M
