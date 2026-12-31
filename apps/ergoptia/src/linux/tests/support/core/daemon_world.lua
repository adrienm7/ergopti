--- tests/support/core/daemon_world.lua

--- ==============================================================================
--- MODULE: Whole Daemon World (Linux tests)
--- DESCRIPTION:
--- Runs the whole daemon entry in process over the recording ports of
--- daemon_ports.lua, suspended in its event loop, so a case types on it exactly
--- as the keyboard hook would and reads the screen, the output, the metrics and
--- the log it left. Ending the case lets the loop return, so the daemon's own
--- clean exit runs too.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.daemon_ports")

local M = {}

local CHARACTERS = "[%z\1-\127\194-\244][\128-\191]*"

local KEY_DOWN, KEY_UP = 1, 0

-- Read-only tables parsed from the shipped manifests: kept between cases,
-- which every stateful module is not.
local KEPT = { "menu.engine.manifest_reader", "settings.engine.features.manifest",
	"settings.engine.features.manifest_data" }

--- A shallow copy of a table.
local function copy(source)
	local out = {}
	for key, value in pairs(source) do out[key] = value end
	return out
end

--- The facts of an ordinary admitted session.
local function facts()
	return {
		now = 100000, magic = "★", delay = 0, delays = {}, mappings = {}, committed = true,
		receipt = { complete = true }, admitted = true, mode = "field", blocked = false, owner_available = true,
		owner_current = true, owner_cached = true,
		context = { app_id = "editor", title = "notes" }, held = {}, roles = {}, unrecorded = {}, markers = {},
		media = {}, disabled_apps = {}, typography = {}, optional = {}, emulated = {}, tap_list = {},
		tap_actions = {}, hold_keys = {}, reminder = {}, reminder_undo = {}, hotstrings_on = true, layout_ready = true, capture_published = true,
		channel_opens = true, channel_reopens = true, channel_closes = true, hook_starts = true,
		metrics_ready = true, lock_protects = true, lock_acquires = true, signals_start = true, restores = true,
		tap_hold_starts = true, tap_hold_withdraws = true, grabbed = true, found_device = "/controlled/event0", hold_token = "token",
		refreshes = false, primes = false, retire_polls = 3, pid = 41, guard_stops = true, selection = "", root = "/nonexistent-controlled-root",
		env = {}, args = { "--device", "/controlled/event0", "--config", "/controlled/hotstrings" },
	}
end

local function lines(world)
	--- @return boolean Whether a log line of a level holds a text.
	function world.logged(level, text)
		for _, line in ipairs(world.log) do
			if line.level == level and line.text:find(text, 1, true) then return true end
		end
		return false
	end
	--- @return table The recorded argument lists of one port call.
	function world.called(name) return world.calls[name] or {} end
	--- @return number
	function world.count(name) return #world.called(name) end
	--- Forgets what was recorded so far, so a case reads only what follows.
	function world.forget()
		world.calls, world.order, world.injected, world.log = {}, {}, {}, {}
	end
end

local function screen(world)
	function world.erase_screen(count)
		local characters = {}
		for character in world.screen:gmatch(CHARACTERS) do characters[#characters + 1] = character end
		world.screen = table.concat(characters, "", 1, math.max(0, #characters - count))
	end
end

--- The keys a user presses, delivered in the hook's own order.
local function keys(world)
	--- Presses and releases one physical key that types a character.
	function world.key(character, code, gap_ms)
		world.now = world.now + (gap_ms or 50)
		world.cb.onPhysical(code or 30, "key", character, KEY_DOWN)
		world.screen = world.screen .. character
		world.cb.onChar(character, code or 30)
		world.cb.onPhysical(code or 30, "key", character, KEY_UP)
	end
	function world.type(text, gap_ms)
		for character in text:gmatch(CHARACTERS) do world.key(character, 30, gap_ms) end
	end
	--- Delivers a control key; a Backspace already deleted on the screen.
	function world.control(name, detail, code)
		world.now = world.now + 50
		if code then world.cb.onPhysical(code, name, nil, KEY_DOWN) end
		if name == "backspace" then world.erase_screen(1) end
		world.cb.onKey(name, detail)
		if code then world.cb.onPhysical(code, name, nil, KEY_UP) end
	end
	function world.backspace() world.control("backspace", nil, 14) end
	--- Runs one turn of the event loop.
	function world.idle() return world.loop.onIdle() end
	function world.tick(times)
		for _ = 1, times or 1 do world.loop.onPeriodic() end
	end
	function world.run_deferred()
		local due = world.deferred
		world.deferred = {}
		for _, fn in ipairs(due) do fn() end
	end
end

--- One automatic mapping and the fields a case adds to it.
--- @param trigger string
--- @param replacement string
--- @param more table|nil
--- @return table
function M.mapping(trigger, replacement, more)
	local out = { trigger = trigger, replacement = replacement, auto_expand = true }
	for key, value in pairs(more or {}) do out[key] = value end
	return out
end

--- Boots the entry until it waits in its event loop, or ends.
local function boot(world)
	local path = assert(package.searchpath("ergopti_hotstrings", package.path), "the daemon entry is not on the path")
	local environment
	local function getenv(name)
		local value = world.env[name]
		if value == nil then return os.getenv(name) end
		return value or nil
	end
	environment = setmetatable({ arg = world.args,
		os = setmetatable({ getenv = getenv,
			execute = function(command) Ports.note(world, "execute", command); return world.execute_result or 0 end,
			exit = function(code)
				-- The first status is the process's: a real exit never returns.
				if world.exit == nil then world.exit = code end
				error("controlled exit " .. tostring(code), 0)
			end },
		{ __index = os }),
		io = setmetatable({ stderr = { write = function(_, ...) Ports.note(world, "stderr", ...) end } }, { __index = io }),
		print = function(...) Ports.note(world, "print", ...) end }, { __index = _G })
	local chunk = assert(loadfile(path))
	setfenv(chunk, environment)
	world.thread = coroutine.create(chunk)
	local ok, detail = coroutine.resume(world.thread)
	world.failure = not ok and tostring(detail) or nil
end

--- Boots one daemon, runs the case on it, then lets its loop return.
--- @param options table World facts overriding the ordinary session.
--- @param body function Receives the world.
function M.run(options, body)
	for _, name in ipairs(KEPT) do require(name) end
	local journal, path_before = copy(package.loaded), package.path
	local world = facts()
	for key, value in pairs(options or {}) do world[key] = value end
	world.calls, world.order, world.log, world.injected, world.deferred, world.screen = {}, {}, {}, {}, {}, ""
	local ok, failure = xpcall(function()
		for _, name in ipairs({ "hotstrings.engine.engine", "hotstrings.engine.word_reset",
			"hotstrings.engine.matcher.preferences", "platform.input.capture_gate",
			"platform.input.hook_supervisor", "shortcuts.engine.script_actions",
			"core.lifecycle.engine.shutdown.coordinator" }) do
			package.loaded[name] = nil
		end
		world.timers = require("tests.fakes").timer_scheduler()
		world.selection_owner = world.selection_owner or Ports.quiet({ stop = function() return true end })
		lines(world)
		screen(world)
		keys(world)
		for name, port in pairs(Ports.build(world)) do package.loaded[name] = port end
		if world.prepare then world.prepare(world) end
		boot(world)
		body(world)
		if world.thread and coroutine.status(world.thread) == "suspended" then
			local resumed, detail = coroutine.resume(world.thread)
			assert(resumed, tostring(world.crash or detail))
		end
	end, debug.traceback)
	for name in pairs(copy(package.loaded)) do
		if journal[name] == nil then package.loaded[name] = nil end
	end
	for name, value in pairs(journal) do package.loaded[name] = value end
	package.path = path_before
	if not ok then error(failure, 0) end
end

--- A booted daemon that must reach its event loop.
--- @param options table|nil
--- @param body function Receives the world.
function M.ready(options, body)
	M.run(options, function(world)
		helpers.assert_eq(world.failure or world.crash or "none", "none", "the daemon boots")
		helpers.assert_true(world.loop ~= nil and world.cb ~= nil, "the daemon waits for keys in its loop")
		body(world)
	end)
end

return M
