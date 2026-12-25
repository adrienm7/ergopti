--- tests/support/platform/input/synthetic_input/session_double.lua

--- ==============================================================================
--- MODULE: A Desktop Session's Clipboard
--- DESCRIPTION:
--- The clipboard adapter over a clipboard that behaves as a desktop's does: it
--- holds formats, one owner at a time, and answers only the exact commands the
--- driver's tools take. A command nobody would understand is an error here.
---
--- FEATURES & RATIONALE:
--- 1. The state is the clipboard itself, so a case reads what the user would
---    paste rather than which calls were made.
--- 2. `on` hooks run before an operation: another application's copy, a refusal
---    or a lost destination arrives there, between two of the driver's steps.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local SystemCommands = require("core.process.engine.system_commands")

local ADAPTER = "clipboard.adapters.clipboard"
local SHELL, DISPLAY, LOGGER = "core.process.adapters.shell_runner", "core.ui.engine.display_server", "core.logger.engine.shim"
local OWNER, STAMP, COUNTER = "clipboard.adapters.owner", "clipboard.adapters.x11_selection_stamp", "clipboard.adapters.wayland_selection_counter"
local OWED, LAYOUT = "clipboard.adapters.owed_restore", "layouts.adapters.keyboard_layout"

--- The commands of a session, as { [command] = operation }.
--- @param kind string "wayland", "xclip" or "xsel".
--- @param quote function
--- @return table commands
--- @return string write The writer's bounded command.
--- @return function|nil target_command Of one format.
local function commands_of(kind, quote)
	local function run(tool, rest, seconds)
		return SystemCommands.path("timeout") .. " " .. (seconds or 1) .. " " .. SystemCommands.path(tool) .. " " .. rest
	end
	local QUIET = " 2>/dev/null"
	if kind == "wayland" then
		return {
			[run("wl-paste", "--no-newline") .. QUIET] = "read",
			[run("wl-paste", "--no-newline --type text/uri-list") .. QUIET] = "uri",
			[run("wl-paste", "--list-types") .. QUIET] = "list",
			["{ " .. run("wl-paste", "--list-types") .. " 2>&1 >/dev/null; } | " .. SystemCommands.path("grep") .. " -qx 'Nothing is copied'"] = "empty",
			[run("wl-copy", "--clear")] = "clear",
			[run("wl-paste", "--primary --no-newline") .. QUIET] = "primary",
		}, SystemCommands.path("timeout") .. " 1 " .. SystemCommands.path("wl-copy"), function(name)
			return run("wl-paste", "--no-newline --type " .. quote(name)) .. QUIET
		end
	end
	if kind == "xsel" then
		return { [run("xsel", "--clipboard --output") .. QUIET] = "read", [run("xsel", "--primary --output") .. QUIET] = "primary" },
			run("xsel", "--clipboard --input")
	end
	return {
		[run("xclip", "-selection clipboard -o") .. QUIET] = "read",
		[run("xclip", "-selection clipboard -t text/uri-list -o") .. QUIET] = "uri",
		[run("xclip", "-selection clipboard -t TARGETS -o") .. QUIET] = "list",
		[run("xclip", "-selection primary -o") .. QUIET] = "primary",
		[run("xclip", "-selection clipboard -t TIMESTAMP -o", 0.5) .. QUIET] = "stamp",
	}, run("xclip", "-selection clipboard -in"), function(name)
		return run("xclip", "-selection clipboard -t " .. quote(name) .. " -o") .. QUIET
	end
end

--- What the clipboard answers to each operation when no hook does: ok, output, reason.
local ANSWERS = {
	primary = function(s) return s.primary ~= nil, s.primary or "", s.primary == nil and "nothing selected" or nil end,
	stamp = function(s) return s.stamp ~= nil, s.stamp or "" end,
	empty = function(s) return s.formats == nil, "" end,
	clear = function(s) s.formats = nil; return true, "" end,
	list = function(s)
		local names = {}
		for index, format in ipairs(s.formats) do names[index] = format.name end
		return true, table.concat(names, "\n") .. "\n"
	end,
	read = function(s)
		local text = s.text()
		return text ~= nil, text or "", text == nil and "no text" or nil
	end,
}
-- The answers an unowned clipboard gives too.
local OWNERLESS = { primary = true, stamp = true, empty = true, clear = true }

--- Answers one operation from the clipboard's own state.
--- @param s table The session.
--- @param operation string
--- @return boolean ok, string output, string|nil reason
local function answer(s, operation)
	if s.formats == nil and not OWNERLESS[operation] then return false, "", "nothing is copied" end
	if ANSWERS[operation] then return ANSWERS[operation](s) end
	local wanted = operation == "uri" and "text/uri-list" or operation:sub(8)
	for _, format in ipairs(s.formats) do if format.name == wanted then return true, format.data end end
	return false, "", "no such format"
end

--- Installs the shell and the modules that touch the clipboard by themselves.
--- @param s table
local function install(s)
	local quote = require(SHELL).quote
	local commands, write, target_command = commands_of(s.kind, quote)
	local function perform(operation, ...)
		s.ops[#s.ops + 1] = operation
		local hook = s.on[operation]
		if hook then
			local results = { hook(...) }
			if #results > 0 then return unpack(results, 1, 3) end
		end
		return answer(s, operation)
	end
	local function operation_of(command)
		if commands[command] then return commands[command] end
		for _, format in ipairs(target_command and s.formats or {}) do
			if command == target_command(format.name) then return "format " .. format.name end
		end
		error("no clipboard tool takes this command: " .. tostring(command), 0)
	end
	package.loaded[SHELL] = {
		quote = quote,
		has_command = function(name) return s.tools[name] == true end,
		exec = function(command) return (select(2, perform(operation_of(command)))) end,
		exec_checked = function(command) return perform(operation_of(command)) end,
		with_exact_stdin = function(command, text)
			assert(command == write, "no clipboard writer takes this command: " .. tostring(command))
			if s.on.compose then s.on.compose(text) end
			return { text = text }
		end,
		run = function(command)
			s.ops[#s.ops + 1] = "write"
			local results = s.on.write and { s.on.write(command.text) } or {}
			if #results > 0 then return results[1] end
			s.formats = { { name = "UTF8_STRING", data = command.text } }
			return true
		end,
	}
	package.loaded[OWNER] = {
		available = function() s.ops[#s.ops + 1] = "owner?"; return s.owner ~= nil end,
		write = function(targets, reported)
			s.ops[#s.ops + 1] = "own"
			if s.on.own then
				local results = { s.on.own(targets, reported) }
				if #results > 0 then return results[1], results[2] end
			end
			s.formats = targets
			return true, reported and s.owner.report or nil
		end,
	}
	package.loaded[STAMP] = {
		owned = function() if s.owned ~= nil then return s.owned end; return s.formats ~= nil end,
		disown = function() s.ops[#s.ops + 1] = "disown"; if s.on.disown then return s.on.disown() end; s.formats = nil; return true end,
		read = function(seconds) return "native", seconds end,
	}
	package.loaded[COUNTER] = { read = function() return "watched" end }
	package.loaded[LAYOUT] = { shortcut_keycode = function(letter, fallback)
		assert(letter == "v", "the paste letter")
		return s.key or fallback
	end }
end

--- Runs a case over a session.
--- @param changes table|nil { kind, display, tools, formats, primary, owner = { report }, on } replaced for the case.
--- @param body function Receives (adapter, session).
function M.run(changes, body)
	local s = { kind = "xclip", formats = { { name = "UTF8_STRING", data = "mine" } }, on = {}, ops = {}, logs = {}, waits = {}, keys = {}, settles = 0 }
	for name, value in pairs(changes or {}) do s[name] = value end
	if s.formats == false then s.formats = nil end
	local display = s.display or (s.kind == "wayland" and "wayland" or "x11")
	if not s.tools then
		s.tools = s.kind == "wayland" and { ["wl-copy"] = true, ["wl-paste"] = true } or { [s.kind] = true }
	end
	--- The text an application would paste, nil without one.
	function s.text()
		local Targets = require("clipboard.adapters.targets")
		for _, format in ipairs(s.formats or {}) do
			if Targets.is_text_equivalent(format.name) and not Targets.BOOKKEEPING[format.name] then return format.data end
		end
		return nil
	end
	--- Another application copies a text.
	function s.copy(text) s.formats = { { name = "UTF8_STRING", data = text } } end
	--- The blocking wait the caller lends.
	function s.sleep(ms)
		s.waits[#s.waits + 1] = ms
		if s.on.sleep then return s.on.sleep(ms, #s.waits) end
	end
	--- The output channel the paste chord goes to.
	s.channel = { emit = function(code, value)
		s.keys[#s.keys + 1] = code .. ":" .. value
		if s.on.key then return s.on.key(code, value, #s.keys) end
		return true
	end }
	local names = { ADAPTER, SHELL, DISPLAY, LOGGER, OWNER, STAMP, COUNTER, OWED, LAYOUT }
	local restore = helpers.keep_loaded(names)
	require(SHELL)
	local ok, err = pcall(function()
		install(s)
		package.loaded[DISPLAY] = { UNKNOWN = "unknown", kind = function() return display end,
			is_wayland = function() return display == "wayland" end, is_x11 = function() return display == "x11" end }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "debug", "info", "warn", "error" }) do
			logger[level] = function(source, text, ...)
				assert(source == ADAPTER, "the log names its module")
				s.logs[#s.logs + 1] = level .. ": " .. text:format(...)
			end
		end
		package.loaded[LOGGER] = logger
		package.loaded[OWED] = { settle = function() s.settles = s.settles + 1; if s.on.settle then s.on.settle() end end,
			owe = function(back, ms) s.owed = { restore = back, ms = ms } end }
		package.loaded[ADAPTER] = nil
		body(require(ADAPTER), s)
	end)
	restore()
	if not ok then error(err, 0) end
end

return M
