--- tests/unit/keyboard/tap_hold/manager/manager_session.lua

--- ==============================================================================
--- MODULE: One Tap-Hold Manager In A Folder Of Its Own (Linux)
--- DESCRIPTION:
--- Starts a real manager on real files, over a keyboard hook double that
--- acknowledges what it is given. A test sees the log lines, each reading of a
--- configuration file, and may answer or refuse any of them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.tap_hold_manager_fixture")
local Scenario = require("tests.support.keyboard.tap_hold_fixture")

local M = {}

local NAME = "tap_hold.engine.manager"
local LEVELS = { "error", "warn", "info", "start", "success", "debug" }

--- The preset on, as a new user has it.
M.PRESET = "[tap_hold]\nenabled = true\ninherit_defaults = true\n"

--- Writes one whole file.
function M.put(path, text)
	local file = assert(io.open(path, "w"))
	assert(file:write(text))
	assert(file:close())
end

--- Writes a scenario's two halves: its keys, and its switch and timings.
--- @param s table A session.
--- @param text string
function M.save(s, text)
	M.put(s.path, Scenario.with_preset(text))
	M.put(s.config_path, Scenario.config(text))
end

--- What was logged since the last call, as "level message".
function M.drain(s)
	local seen = {}
	for index = 1, #s.said do seen[index], s.said[index] = s.said[index], nil end
	return seen
end

--- Asserts that `refused` answers nothing, after exactly `reads` file readings.
function M.assert_unanswered(s, reads, refused, message)
	s.reads = 0
	local answer = refused()
	helpers.assert_eq({ answered = answer ~= nil, reads = s.reads }, { answered = false, reads = reads }, message)
end

--- Runs `act` at the `n`th reading from now; what it returns is that reading.
function M.at_reading(s, n, act)
	s.reads = 0
	s.on_read = function(_, count) if count == n then return act() end end
end

--- Asserts that `current` answers false for each file read with another content
--- or another status alone, or when the daemon pauses at its last reading.
function M.assert_reads_all(s, current)
	helpers.assert_eq(current(), true, "nothing changed")
	for name, asked in pairs({ keys = s.path, settings = s.config_path, defaults = s.defaults }) do
		for part, answer in pairs({ content = { "another", "ok" }, status = {} }) do
			s.on_read = function(path)
				if path ~= asked then return nil end
				if part == "content" then return answer end
				s.on_read = nil
				return { require("core.fs.adapters.file_system").read_with_status(path), "stale" }
			end
			helpers.assert_eq(current(), false, name .. " " .. part)
			s.on_read = nil
			helpers.assert_eq(current(), true, name .. " as before")
		end
	end
	M.at_reading(s, 3, function() s.manager.set_paused(true) end)
	helpers.assert_eq(current(), false, "a pause during the reading")
	s.on_read, s.reads = nil, 0
	helpers.assert_eq({ current(), s.reads }, { false, 0 }, "once retired, nothing is read")
end

--- A hook that keeps what it was given. `s.install` may answer in its place.
local function hook_of(s)
	local hook = Fixture.fake_hook()
	function hook.set_remapper(engine, on_tap)
		if s.install then return s.install(engine, on_tap) end
		hook.engine, hook.on_tap = engine, on_tap
		return true
	end
	function hook.keyboard_of() return nil end
	function hook.set_home_row(machine, trace) hook.home_row, hook.trace = machine, trace end
	return hook
end

--- The reader every capture uses: counted, and answered by `s.on_read` if it returns.
local function counted(s, read)
	local ours = { [s.path] = true, [s.config_path] = true, [s.defaults] = true }
	return function(path)
		if not ours[path] then return read(path) end
		s.reads = s.reads + 1
		if s.on_read then
			local answer = s.on_read(path, s.reads)
			if answer then return answer[1], answer[2] end
		end
		return read(path)
	end
end

--- The options a start accepts, with `over` put on top; false removes one.
local function options_of(s, over)
	local options = { keyboard_hook = s.hook, defaults_path = s.defaults, user_path = s.path, config_path = s.config_path,
		action_names = function()
			if s.on_names then s.on_names() end
			return { "copy", "script_reload" }
		end,
		execute_action = function(action, binding)
			s.actions[#s.actions + 1] = action .. "@" .. tostring(binding)
			return true
		end,
		on_text_injected = function(text) s.injected[#s.injected + 1] = text end }
	for name, value in pairs(over or {}) do
		if value == false then options[name] = nil else options[name] = value end
	end
	return options
end

--- Listens to the manager's log; returns what stops it.
local function listen(s)
	local Logger, kept = require("core.logger.engine.shim"), {}
	for _, level in ipairs(LEVELS) do
		kept[level] = Logger[level]
		Logger[level] = function(tag, fmt, ...)
			if tag == NAME then s.said[#s.said + 1] = level .. " " .. string.format(fmt, ...) end
		end
	end
	return function() for level, method in pairs(kept) do Logger[level] = method end end
end

--- Keeps what a session replaces; returns what puts it back.
local function keep()
	local Loader = require("tap_hold.engine.loader")
	local targets = { { package.loaded, NAME }, { package.loaded, "keyboard.engine.layers.nav_layer" },
		{ require("core.fs.adapters.file_system"), "read_with_status" }, { require("settings.engine.paths"), "config" },
		{ Loader, "load" }, { Loader, "load_document" }, { Loader, "read_config" } }
	for _, target in ipairs(targets) do target[3] = target[1][target[2]] end
	return function() for _, target in ipairs(targets) do target[1][target[2]] = target[3] end end
end

--- Runs `body` with a session, then puts everything back.
--- @param spec table|nil { text, chords = the pairs' config.toml, layers = true for
---   the recommended layer, idle = true to leave the manager unstarted }.
--- @param body function body(s): s.manager, s.hook, s.path, s.config_path,
---   s.start(over), s.reads, s.on_read(path, n), s.install(engine, on_tap).
function M.run(spec, body)
	spec = spec or {}
	local folder = os.tmpname()
	assert(os.remove(folder))
	assert(os.execute("mkdir '" .. folder .. "'"))
	local s = { folder = folder, path = folder .. "/tap_hold.toml", config_path = folder .. "/config.toml",
		defaults = Fixture.DEFAULTS, said = {}, reads = 0, actions = {}, injected = {} }
	local restore, silence = keep(), listen(s)
	local ok, why = pcall(function()
		M.save(s, spec.text or M.PRESET)
		M.put(folder .. "/pairs.toml", spec.chords or "[mod_combos]\nenabled = false\n")
		if spec.layers then require("tests.support.nav_layer_fixture").write(folder) end
		local route = require("settings.engine.paths").config
		require("settings.engine.paths").config = function(name)
			return name == "config.toml" and folder .. "/pairs.toml" or route(name)
		end
		local Files = require("core.fs.adapters.file_system")
		Files.read_with_status = counted(s, Files.read_with_status)
		helpers.load_module("keyboard.engine.layers.nav_layer")
		s.manager, s.hook = helpers.load_module(NAME), hook_of(s)
		package.loaded[NAME] = s.manager
		s.start = function(over) return s.manager.init(options_of(s, over)) end
		if not spec.idle then assert(s.start() == true, "the manager starts") end
		s.reads = 0
		body(s)
	end)
	s.install, s.on_read, s.on_names = nil, nil, nil
	restore()
	if s.manager then pcall(s.manager._reset_for_test) end
	silence()
	os.execute("rm -r '" .. folder .. "'")
	if not ok then error(why, 0) end
end

return M
