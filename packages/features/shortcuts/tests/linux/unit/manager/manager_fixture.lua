--- tests/unit/shortcuts/manager/manager_fixture.lua

--- ==============================================================================
--- MODULE: Shortcuts Manager Fixture
--- DESCRIPTION:
--- Loads a fresh Linux shortcuts manager over recording doubles of everything it
--- reaches: clipboard, key and text output, focus admission, metrics, clock,
--- event loop, keyboard hook and logger. A test reads what the user would see:
--- the keys pressed, the text typed, what was refused and what was logged.
--- ==============================================================================

local M = {}

M.MANAGER = "shortcuts.engine.manager"

-- Every module name a case may replace, restored after it.
local NAMES = {
	M.MANAGER,
	"clipboard.adapters.clipboard",
	"core.events.loop",
	"gestures.engine.combo_emitter",
	"hotstrings.engine.injector",
	"metrics.engine.keystats",
	"platform.focus.window_info",
	"platform.input.keyboard_hook",
	"core.logger.engine.shim",
	"core.logger.engine.monotonic",
	"shortcuts.engine.caps_word_auto_off",
	"layouts.adapters.keyboard_layout",
	"layouts.engine.registry.emulation",
	"core.fs.engine.paths",
	"core.text.engine.toml_codec.writer",
	"core.text.engine.toml_codec",
	"core.text.engine.json",
	"core.text.engine.unicode_case",
	"menu.engine.manifest_reader",
	"settings.engine.paths",
}

--- A logger that keeps each line with its level.
--- @param logs table
--- @return table
local function recording_logger(logs)
	return setmetatable({}, { __index = function(_, level)
		return function(_, format, ...)
			logs[#logs + 1] = { level = level, text = string.format(format, ...) }
		end
	end })
end

--- The compiled CapsWord policy of the given settings, over every declared kind.
--- @param auto_off table The real settings module.
--- @param overrides table|nil { idle, terminators, pointer = {kind=bool}, keys = {kind=bool} }
--- @return table policy
function M.compile(auto_off, overrides)
	overrides = overrides or {}
	local Policy = require("keyboard.engine.caps_word_auto_off")
	local kinds, pointer, key_kinds = auto_off.pointer_kinds(), {}, {}
	for _, kind in ipairs(kinds) do
		pointer[kind] = true
		if overrides.pointer and overrides.pointer[kind] ~= nil then pointer[kind] = overrides.pointer[kind] end
	end
	for _, kind in ipairs(Policy.KEY_KINDS) do
		key_kinds[kind] = true
		if overrides.keys and overrides.keys[kind] ~= nil then key_kinds[kind] = overrides.keys[kind] end
	end
	return assert(Policy.compile({ idle_timeout_seconds = overrides.idle or 0,
		terminators = overrides.terminators or { "space" }, pointer = pointer, key_kinds = key_kinds }, kinds))
end

local function new_world()
	local world = { logs = {}, combos = {}, codes = {}, injected = {}, records = {}, deferred = {}, transforms = {},
		now = 100000, resolution = 0, selected = "word", clip_ok = true, clip_reason = nil,
		read_ok = true, clipboard = "pasted", current = true, cached = true, defer_ok = true,
		inject_result = { ok = true }, codes_ok = true, app = "editor" }
	world.destination = {
		current = function() if world.on_current then world.on_current() end return world.current end,
		cached = function() return world.cached end,
	}
	world.owner = function() return world.destination end

	--- Whether a line of this level contains the text.
	function world.logged(level, needle)
		for _, line in ipairs(world.logs) do
			if line.level == level and line.text:find(needle, 1, true) then return true end
		end
		return false
	end
	return world
end

local function install_doubles(world)
	package.loaded["core.logger.engine.shim"] = recording_logger(world.logs)
	package.loaded["core.logger.engine.monotonic"] = {
		now_ms = function() return world.now end,
		resolution_ms = function() return world.resolution end,
	}
	package.loaded["clipboard.adapters.clipboard"] = {
		transform_selection = function(transform, emit, sleep, publication)
			local replacement = transform(world.selected)
			world.transforms[#world.transforms + 1] = { replacement = replacement, emit = emit, sleep = sleep,
				publication = publication }
			return world.clip_ok, world.clip_reason
		end,
		read_checked = function()
			return world.read_ok, world.clipboard, world.read_reason
		end,
	}
	package.loaded["core.events.loop"] = {
		sleep_ms = function() return true end,
		defer = function(fn, delay)
			if not world.defer_ok then return false end
			world.deferred[#world.deferred + 1] = { fn = fn, delay = delay }
			return true
		end,
	}
	package.loaded["gestures.engine.combo_emitter"] = {
		press = function(combo, publication)
			world.combos[#world.combos + 1] = combo
			world.combo_publication = publication
			return world.refuse_at ~= #world.combos
		end,
		press_codes = function(mods, codes, label)
			world.codes[#world.codes + 1] = { mods = mods, codes = codes, label = label }
			return world.codes_ok, { kind = "sent" }
		end,
	}
	package.loaded["hotstrings.engine.injector"] = {
		inject = function(backspaces, text, flag, _, publication)
			world.injected[#world.injected + 1] = { backspaces = backspaces, text = text, flag = flag,
				publication = publication }
			-- The text typed lands among the keys, so a sequence reads in order.
			world.combos[#world.combos + 1] = "type " .. text
			if world.refuse_at == #world.combos then return { ok = false } end
			return world.inject_result
		end,
	}
	package.loaded["metrics.engine.keystats"] = {
		record_shortcut = function(app, key)
			world.records[#world.records + 1] = { app = app, key = key }
			if world.on_record then world.on_record() end
		end,
	}
	package.loaded["platform.focus.window_info"] = { focused_app_id = function() return world.app end }
	local hook = require("tests.support.keyboard.caps_word_lock_hook_fake").new()
	hook.arm_action_one_shot = function() return world.armed, world.refusal end
	hook.arm_action_sticky = function(codes)
		world.sticky = codes
		return world.armed, world.refusal
	end
	world.hook = hook
	package.loaded["platform.input.keyboard_hook"] = hook

	package.loaded["shortcuts.engine.caps_word_auto_off"] = nil
	local real = require("shortcuts.engine.caps_word_auto_off")
	local auto_off = setmetatable({
		refresh = function() world.refreshes = (world.refreshes or 0) + 1 return true end,
		policy = function()
			if world.policy_error then error(world.policy_error, 0) end
			return world.policy
		end,
	}, { __index = real })
	world.auto_off = auto_off
	package.loaded["shortcuts.engine.caps_word_auto_off"] = auto_off
	world.policy = M.compile(real)
end

--- Runs body over a freshly loaded manager and restores every replaced module.
--- @param options table|nil { prepare = fn(world), init = table|false }
--- @param body function body(world, manager)
function M.with(options, body)
	options = options or {}
	local saved = {}
	for _, name in ipairs(NAMES) do saved[name] = package.loaded[name] end
	local preloads = {}
	for _, name in ipairs(NAMES) do preloads[name] = package.preload[name] end
	local world = new_world()
	local ok, failure = pcall(function()
		install_doubles(world)
		if options.prepare then options.prepare(world) end
		package.loaded[M.MANAGER] = nil
		local manager = require(M.MANAGER)
		if options.init ~= false then
			local init = { persist = false, capture_text_owner = world.owner }
			for key, value in pairs(options.init or {}) do init[key] = value end
			if init.enabled == nil and not init.persist then init.enabled = true end
			manager.init(init)
		end
		body(world, manager)
	end)
	for _, name in ipairs(NAMES) do
		package.loaded[name], package.preload[name] = saved[name], preloads[name]
	end
	if not ok then error(failure, 0) end
end

--- Loads a manager whose manifest answers `value` as one default.
--- @param key string The manifest path whose default is replaced.
--- @param value any The default it answers.
--- @return boolean ok, string|nil message What the load raised.
function M.load_with_default(key, value)
	return pcall(M.with, { init = false, prepare = function()
		local real = require("menu.engine.manifest_reader")
		package.loaded["menu.engine.manifest_reader"] = setmetatable({ default_for = function(path)
			if path == key then return value end
			return real.default_for(path)
		end }, { __index = real })
	end }, function() end)
end

--- A config.toml holding content, removed after body.
--- @param content string|nil nil leaves the file absent.
--- @param body function body(path)
function M.with_config(content, body)
	local path = os.tmpname()
	os.remove(path)
	if content then M.write(path, content) end
	local ok, failure = pcall(body, path)
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(failure, 0) end
end

--- @param path string
--- @param content string
function M.write(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	assert(handle:close())
end

--- @param path string
--- @return string
function M.read(path)
	local handle = assert(io.open(path, "rb"))
	local content = handle:read("*a")
	handle:close()
	return content
end

return M
