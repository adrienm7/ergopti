--- tests/unit/keyboard/tap_hold/manager/test_manager_contracts.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold Manager Refuses And Says (Linux)
--- DESCRIPTION:
--- A wrong start or a wrong request changes nothing, names what is wrong and
--- blames its caller. A change that installs says so in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.input_owner_fixture")
local Logger = require("core.logger.engine.shim")

local LOG = "tap_hold.engine.manager"

--- Runs `body` with everything the manager logs kept as "level message".
local function listening(body)
	local said, kept = {}, {}
	for _, level in ipairs({ "error", "info", "start", "success", "debug" }) do
		kept[level] = Logger[level]
		Logger[level] = function(tag, fmt, ...)
			if tag == LOG then said[#said + 1] = level .. " " .. string.format(fmt, ...) end
		end
	end
	local ok, err = pcall(body, said)
	for level, method in pairs(kept) do Logger[level] = method end
	if not ok then error(err, 0) end
end

--- What was logged since the last call.
local function drain(said)
	local seen = {}
	for index = 1, #said do seen[index], said[index] = said[index], nil end
	return seen
end

--- A manager not started yet, and options it accepts.
local function fresh()
	local kept = package.loaded["tap_hold.engine.manager"]
	local manager = helpers.load_module("tap_hold.engine.manager")
	package.loaded["tap_hold.engine.manager"] = kept
	local door = function() end
	local function options(over, hook_over)
		local hook = { set_remapper = door, key_text = door, held_modifiers = door, held_text_modifier_codes = door,
			held_shortcut_modifier_codes = door }
		for name, value in pairs(hook_over or {}) do hook[name] = value end
		local made = { keyboard_hook = hook, execute_action = door, action_names = door, on_text_injected = door,
			defaults_path = "/nonexistent/defaults.toml", user_path = "/nonexistent/tap_hold.toml" }
		for name, value in pairs(over or {}) do made[name] = value end
		return made
	end
	return manager, options
end

local function start_cases()
	helpers.it("names what a start is missing and blames the caller", function()
		local manager, options = fresh()
		local call = assert(loadstring("return function(init, o) local made = init(o) return made end", "=caller"))()
		local function refused(message, given)
			local ok, err = pcall(call, manager.init, given)
			helpers.assert_eq({ ok, err }, { false, "caller:1: " .. message })
		end
		refused("tap-hold manager options must be a table", 3)
		refused("tap-hold dry_run must be a boolean", options({ dry_run = 1 }))
		local hook = "tap-hold manager requires a keyboard hook with set_remapper(), key_text(), held_modifiers(), "
			.. "held_text_modifier_codes() and held_shortcut_modifier_codes()"
		refused(hook, options({ keyboard_hook = 3 }))
		for _, port in ipairs({ "set_remapper", "key_text", "held_modifiers", "held_text_modifier_codes",
			"held_shortcut_modifier_codes" }) do
			refused(hook, options(nil, { [port] = 3 }))
		end
		for _, name in ipairs({ "execute_action", "action_names", "on_text_injected", "defaults_path", "user_path" }) do
			refused("tap-hold manager requires " .. name, options({ [name] = 3 }))
		end
		refused("tap-hold manager requires user_path", options({ user_path = "" }))
		refused("tap-hold manager config_path must be a path", options({ config_path = "" }))
		refused("tap-hold manager config_path must be a path", options({ config_path = 3 }))
		helpers.assert_eq({ manager.is_initialized(), manager.feature_enabled() }, { false })
	end)

	helpers.it("answers no request before it is started", function()
		local manager = fresh()
		for _, name in ipairs({ "reload", "configuration_snapshot", "apply_configuration", "restore_configuration",
			"set_enabled", "set_paused", "set_game", "keys", "lone_tap_max_ms", "set_lone_tap_max_ms",
			"one_shot_timeout_ms", "set_one_shot_timeout_ms", "watch_home_row" }) do
			local ok, err = pcall(manager[name], true)
			helpers.assert_true(not ok and tostring(err):find("tap-hold manager used before init()", 1, true) ~= nil,
				name .. ": " .. tostring(err))
		end
	end)
end

local function running_cases()
	helpers.it("refuses a wrong request by name and keeps what runs", function()
		Fixture.with_manager_session({}, function(s)
			listening(function(said)
				local manager = s.manager
				local engine = manager.configuration_snapshot().engine
				helpers.assert_eq(manager.apply_configuration(3), false)
				helpers.assert_eq(drain(said), { "error Tap-hold scope candidate must be a decoded document — nothing changed." })
				for _, snapshot in ipairs({ 3, {}, { loaded = {} }, { one_shot = {} } }) do
					helpers.assert_eq(manager.restore_configuration(snapshot), false)
					helpers.assert_eq(drain(said), { "error Tap-hold configuration snapshot is invalid — nothing restored." })
				end
				helpers.assert_eq(manager.set_enabled("no"), false)
				helpers.assert_eq(drain(said), { "error Tap-hold state must be a boolean — nothing changed." })
				helpers.assert_true(manager.configuration_snapshot().engine == engine)
			end)
		end)
	end)

	helpers.it("says each switch it made, and whose focus skips the tap-holds", function()
		Fixture.with_manager_session({}, function(s)
			listening(function(said)
				local manager = s.manager
				helpers.assert_eq(manager.set_enabled(false), true)
				helpers.assert_eq(manager.is_enabled(), false)
				helpers.assert_eq(drain(said), { "info Tap-holds switched off." })
				helpers.assert_eq(manager.set_enabled(true), true)
				helpers.assert_eq(drain(said), { "info Tap-holds switched on." })
				manager.set_game(true)
				manager.set_game(true)
				helpers.assert_eq(drain(said), { "info Tap-holds skipped: a game has the focus." })
				manager.set_game(false)
				helpers.assert_eq(drain(said), { "info Tap-holds back: a game left the focus." })
				helpers.assert_eq(manager.watch_home_row(function() end), false)
			end)
		end)
	end)

end

local function failing_cases()
	helpers.it("keeps the previous configuration when a candidate or a file is refused", function()
		Fixture.with_manager_session({}, function(s)
			listening(function(said)
				local manager = s.manager
				local before = manager.configuration_snapshot()
				helpers.assert_eq(manager.apply_configuration({}, "no receipt"), false)
				local line = drain(said)[1]
				helpers.assert_true(line:find("error Tap-hold scope candidate refused, the previous configuration stays: ",
					1, true) == 1, line)
				local Loader = require("tap_hold.engine.loader")
				local load = Loader.load
				Loader.load = function() return load() end
				helpers.assert_eq(manager.reload(), false)
				Loader.load = load
				line = drain(said)[1]
				helpers.assert_true(line:find("error Tap-hold reload failed, the previous configuration stays: ", 1, true) == 1,
					line)
				helpers.assert_true(manager.configuration_snapshot().engine == before.engine)
				helpers.assert_eq(manager.apply_configuration({}), true)
				helpers.assert_eq(manager.restore_configuration(before), true)
				helpers.assert_true(manager.configuration_snapshot().engine == before.engine)
			end)
		end)
	end)

	helpers.it("says a hook that throws, and restores the switch it could not install", function()
		Fixture.with_manager_session({}, function(s)
			listening(function(said)
				local manager, hook = s.manager, s.hook
				local install = hook.set_remapper
				hook.set_remapper = function() error("unplugged", 0) end
				helpers.assert_eq(manager.set_enabled(false), false)
				helpers.assert_eq({ manager.is_enabled(), manager.is_active() }, { true, false })
				helpers.assert_eq(drain(said), { "error Tap-hold switch installation failed: unplugged." })
				helpers.assert_eq(manager.reload(), false)
				local lines = drain(said)
				helpers.assert_eq(lines[#lines], "error Tap-hold installation failed: unplugged.")
				hook.set_remapper = install
				helpers.assert_eq(manager.reload(), true)
				helpers.assert_eq(manager.is_active(), true)
			end)
		end)
	end)
end

helpers.describe("tap-hold manager: a wrong start (manager-contracts)", start_cases)
helpers.describe("tap-hold manager: a running one (manager-contracts)", running_cases)
helpers.describe("tap-hold manager: a refused change (manager-contracts)", failing_cases)
