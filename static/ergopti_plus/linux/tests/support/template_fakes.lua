--- tests/support/template_fakes.lua

--- ==============================================================================
--- MODULE: Hotstring Template Fakes (Linux suite)
--- DESCRIPTION:
--- The fake operating system of the template tests: the provider sources of
--- hotstrings/engine/template_providers.lua and the operation sink of
--- hotstrings/engine/template_executor.lua, both recording what they were asked.
--- Each test overrides only the source it exercises, so a source that is not
--- supposed to be read fails loudly when it is.
--- ==============================================================================

local M = {}

--- The provider sources of a quiet desktop.
--- @param overrides table|nil Replacements by source name.
--- @return table sources
--- @return table calls Names of the sources that were read, in order.
function M.sources(overrides)
	local calls = {}
	local function recorded(name, fn)
		return function(...)
			calls[#calls + 1] = name
			return fn(...)
		end
	end
	local sources = {
		clipboard = {
			read_checked = recorded("clipboard", function() return true, "https://docs.google.com/spreadsheets/d/1AbC_dEf-9/edit#gid=0" end),
			has_primary_reader = function() return true end,
			read_primary = recorded("selection", function() return true, "selected words" end),
			read_selection = recorded("selection_copy", function() return true, "copied words" end),
		},
		sleep_ms = function() end,
		emit_combo = function() return true end,
		focused = recorded("focused", function() return { appId = "org.example.Editor", windowTitle = "notes.txt - Editor" } end),
		is_terminal = function() return false end,
		browser_url = recorded("url", function() return "https://example.org/a/b?q=1" end),
		personal_field = recorded("pi", function(field) return "value of " .. field end),
		config_dir = function() return "/config" end,
		language = function() return "fr" end,
		getenv = function(name)
			return ({ USER = "ada", LANG = "fr_FR.UTF-8" })[name]
		end,
		read_small = function(path)
			if path == "/proc/sys/kernel/hostname" then return "workstation\n" end
			if path == "/sys/class/power_supply/BAT0/type" then return "Battery\n" end
			if path == "/sys/class/power_supply/BAT0/capacity" then return "87\n" end
			if path == "/sys/class/power_supply/AC/type" then return "Mains\n" end
			return nil
		end,
		read_file = function(path)
			if path == "/config/notes/greeting.txt" then return "hello from a file", "ok" end
			return nil, "absent"
		end,
		realpath = function(path) return path end,
		list_directory = function() return { "AC", "BAT0" } end,
	}
	for name, source in pairs(overrides or {}) do sources[name] = source end
	return sources, calls
end

--- A recording operation sink for the template executor.
--- @param overrides table|nil Replacements by sink function name.
--- @return table sink
--- @return table events Everything the executor asked, in order.
--- @return table timers Waits scheduled, `{ ms, fn }`.
function M.sink(overrides)
	local events, timers = {}, {}
	local sink = {
		inject = function(erase, atoms)
			events[#events + 1] = { "inject", erase, atoms }
			return { ok = true }
		end,
		caret_steps = function(text) return require("hotstrings.engine.injector").caret_steps(text) end,
		chord = function(chord) return { mods = {}, key = chord } end,
		notify = function(text) events[#events + 1] = { "notify", text } end,
		beep = function() events[#events + 1] = { "beep" } end,
		open = function(url) events[#events + 1] = { "open", url }; return true end,
		workflow = function(id) events[#events + 1] = { "workflow", id }; return true end,
		after = function(ms, fn) timers[#timers + 1] = { ms = ms, fn = fn } end,
	}
	for name, fn in pairs(overrides or {}) do sink[name] = fn end
	return sink, events, timers
end

return M
