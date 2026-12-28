--- tests/unit/keyboard/tap_hold/manager/manager_ports_world.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold Manager Hands To The Engines It Builds
--- DESCRIPTION:
--- Runs the real manager with the real engines, and keeps what each constructor
--- was handed: the engine's options, the pair engine's options and ports, and
--- the pair source's own inventory, whose answers a case may replace.
--- ==============================================================================

local M = {}

local Fixture = require("tests.support.core.input_owner_fixture")

--- A replacement of one field, as { restore } of what was there.
--- @return function restore
function M.replace(target, name, value)
	local kept = rawget(target, name)
	rawset(target, name, value)
	return function() rawset(target, name, kept) end
end

--- Wraps the pair source's constructor: its inventory answers through `world`.
local function watch_source(world)
	local Source = package.loaded["shortcuts.engine.key_combinations"]
	local new = Source.new
	Source.new = function(options)
		local owner = new(options)
		world.source_options = options
		local capture = owner.capture_collision_inventory
		owner.capture_collision_inventory = function()
			world.inventories = world.inventories + 1
			local inventory = capture()
			if world.inventory then inventory = world.inventory(inventory) end
			return inventory
		end
		return owner
	end
end

local function watch_engines(world)
	local Engine = package.loaded["tap_hold.engine.engine"]
	local new = Engine.new
	Engine.new = function(options)
		world.engine_options = options
		return world.engine and world.engine(new, options) or new(options)
	end
	local Pairs = package.loaded["keyboard.engine.keys.combination_engine"]
	local join = Pairs.new
	Pairs.new = function(base, options, receivers, projection, roll)
		world.pair = { base = base, options = options, receivers = receivers, projection = projection, roll = roll }
		local engine = join(base, options, receivers, projection, roll)
		local configure = engine.configure
		engine.configure = function(self, selected, ports, filtered, rolls)
			world.pair = { base = base, options = selected, receivers = ports, projection = filtered, roll = rolls }
			if world.configure then return world.configure() end
			return configure(self, selected, ports, filtered, rolls)
		end
		return engine
	end
end

--- Answers for the layer reader: what it was asked to load, and an observation
--- of its sources that `world.observation` makes.
local function watch_layer(world)
	package.loaded["keyboard.engine.layers.nav_layer"] = nil
	local Layer = require("keyboard.engine.layers.nav_layer")
	local load = Layer.load
	world.layer_loads, world.observed = {}, 0
	Layer.load = function(options)
		world.layer_loads[#world.layer_loads + 1] = options
		return load(options)
	end
	Layer.capture_source_observation = function()
		world.observed = world.observed + 1
		return world.observation()
	end
end

--- Keeps the engines the hook is handed and the function a tap goes through.
local function watch_hook(world, hook)
	local install = hook.set_remapper
	hook.set_remapper = function(engine, on_tap)
		world.installed[#world.installed + 1] = engine or "none"
		if on_tap then world.tap = on_tap end
		if world.install then return world.install(engine) end
		return install(engine, on_tap)
	end
end

--- Runs `body` with the session and what its constructors were handed.
--- @param options table with_manager_session() options, plus `config`, the text
---   of config.toml, and `observation`, which answers for the layer reader.
--- @param body function body(session, world)
function M.session(options, body)
	local world = { inventories = 0, installed = {} }
	local given = {}
	for name, value in pairs(options) do given[name] = value end
	given.before_manager = function(s)
		if options.config then s.bytes = options.config end
		watch_source(world)
		watch_engines(world)
		watch_hook(world, s.hook)
		if options.observation then
			world.observation = options.observation
			watch_layer(world)
		end
		if options.before_manager then options.before_manager(s, world) end
	end
	Fixture.with_manager_session(given, function(s) body(s, world) end)
end

--- Stops the session's manager and starts it again with other options.
--- @return any What init() answered.
function M.restart(s, over)
	assert(s.manager._reset_for_test())
	local given = { keyboard_hook = s.hook, action_names = function() return { "copy" } end, on_text_injected = function() end,
		execute_action = function(action, binding) s.actions[#s.actions + 1] = { action, binding }; return true end,
		defaults_path = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml"), user_path = s.tap_path,
		config_path = require("tests.support.keyboard.tap_hold_fixture").config_path(s.tap_path) }
	for name, value in pairs(over) do given[name] = value end
	return s.manager.init(given)
end

--- Puts doubles in the module cache while `body` runs.
--- @param doubles table module name -> what require() answers.
function M.with_modules(doubles, body)
	local kept = {}
	for name, double in pairs(doubles) do kept[name], package.loaded[name] = { package.loaded[name] }, double end
	local ok, why = pcall(body)
	for name, module in pairs(kept) do package.loaded[name] = module[1] end
	if not ok then error(why, 0) end
end

--- Counts the files read while `body` runs.
function M.reads(body)
	local Files = require("core.fs.adapters.file_system")
	local read, count = Files.read_with_status, 0
	Files.read_with_status = function(path)
		count = count + 1
		return read(path)
	end
	local ok, why = pcall(body)
	Files.read_with_status = read
	if not ok then error(why, 0) end
	return count
end

--- Keeps what one module logs as "level message" while `body` runs.
function M.listening(log, body)
	local Logger = require("core.logger.engine.shim")
	local said, kept = {}, {}
	for _, level in ipairs({ "error", "warn", "info", "debug" }) do
		kept[level] = Logger[level]
		Logger[level] = function(tag, fmt, ...)
			if tag == log then said[#said + 1] = level .. " " .. string.format(fmt, ...) end
		end
	end
	local ok, why = pcall(body, said)
	for level, method in pairs(kept) do Logger[level] = method end
	if not ok then error(why, 0) end
end

return M
