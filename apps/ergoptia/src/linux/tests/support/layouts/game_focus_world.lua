--- tests/support/layouts/game_focus_world.lua

--- ==============================================================================
--- MODULE: Game Focus World
--- DESCRIPTION:
--- A mutable world around layouts/engine/game_keys_focus.lua for the cases the
--- ready-made fixture answers for: the layout switcher keeps its answers until
--- the test gives them, each reader can start failing, and every effect goes to
--- one journal, so a test states the order of the effects and not only their
--- count. with_modules lends doubles to a body for the daemon's own wiring.
--- ==============================================================================

local M = {}

local MODULE = "layouts.engine.game_keys_focus"
local LOGGER = "core.logger.engine.shim"

-- The evdev codes of the keys the tests press, and two entries that name no key.
local KEYS = { KeyT = 20, KeyW = 17, Enter = 28, Escape = 1, Backquote = 41, AltRight = 100 }

--- The physical-key registry of the world.
--- @return table
function M.registry()
	local keys = { Wheel = { kind = "wheel", evdev = 8 }, Fn = { kind = "key" }, Nameless = false }
	for code, evdev in pairs(KEYS) do keys[code] = { kind = "key", evdev = evdev } end
	return { keys = keys }
end

--- A session layout as the switcher lists it.
--- @param id string
--- @param active boolean|nil
--- @return table
function M.choice(id, active) return { id = id, label = id, active = active == true } end

--- The switcher: selections and refreshes wait in world.pending for the test.
local function switcher_of(world)
	return {
		choices = function() return world.choices end,
		refresh = function(done) world.log("refresh"); world.listed = done end,
		select = function(id, done)
			world.log("select:" .. id)
			world.pending[#world.pending + 1] = { id = id, done = done }
		end,
	}
end

--- Reads one world field, or fails as an unreadable configuration does.
local function reader(world, name)
	return function()
		if world.broken[name] then error(name .. " is unreadable", 0) end
		return world[name]
	end
end

--- The collaborators M.init takes, over a world.
--- @param world table
--- @return table deps
function M.deps(world)
	local function logged(text) return function() world.log(text) end end
	return {
		settings = reader(world, "settings"), chat_settings = reader(world, "chat_settings"),
		emulation = reader(world, "emulation"), registry = M.registry,
		switcher = function() return world.switcher end,
		set_game = function(game) world.log("game:" .. tostring(game)) end,
		held_modifiers = function() world.held_reads = world.held_reads + 1; return world.held end,
		indicator = { show = logged("show"), hide = logged("hide") },
		look = {
			update = function(app, state) world.log("look:" .. tostring(app) .. ":" .. state) end,
			key_changed = logged("key_changed"), settings_changed = logged("settings_changed"), stop = logged("stop"),
			refused = function(app) return world.refused[app] end,
		},
	}
end

--- The driver's logger, each error counted in world.errors and the level of
--- each line kept in world.lines.
--- @param world table
--- @return table logger
function M.counting_logger(world)
	world.errors, world.lines = 0, {}
	local real, double = require(LOGGER), {}
	for _, level in ipairs({ "info", "start", "success", "warn", "error", "debug" }) do
		double[level] = function(tag, ...)
			assert(tag ~= "", "a log line names its module")
			world.lines[#world.lines + 1] = level
			if level == "error" then world.errors = world.errors + 1 end
			return real[level](tag, ...)
		end
	end
	return setmetatable(double, { __index = real })
end

--- A fresh module over a world: the game « game » (physical, chat on Enter),
--- an active AZERTY layout, the installed Ergopti layout and a US one.
--- @param changes table|nil World fields to replace.
--- @return table Focus The module, initialised.
--- @return table world
function M.build(changes)
	local world = { journal = {}, pending = {}, broken = {}, refused = {}, held = {}, held_reads = 0,
		settings = { choice = "physical", apps = { game = "physical" } },
		chat_settings = { default_keys = { "Enter" }, apps = {}, resync_key = "Backquote" },
		emulation = { active = true, ergopti = true },
		choices = { M.choice("fr", true), M.choice("fr(ergopti)"), M.choice("us") } }
	world.log = function(text) world.journal[#world.journal + 1] = text end
	world.switcher = switcher_of(world)
	for name, value in pairs(changes or {}) do world[name] = value end
	--- The effects since the last call.
	world.take = function()
		local taken = table.concat(world.journal, " ")
		world.journal = {}
		return taken
	end
	--- Answers the oldest waiting selection as the desktop does.
	world.answer = function(ok)
		local waiting = table.remove(world.pending, 1)
		if ok then
			for _, choice in ipairs(world.choices) do choice.active = choice.id == waiting.id end
		end
		waiting.done(ok, "refused by the desktop")
	end
	local Focus
	M.with_modules({ [LOGGER] = M.counting_logger(world) }, function()
		package.loaded[MODULE] = nil
		Focus = require(MODULE)
	end)
	Focus.init(M.deps(world))
	return Focus, world
end

--- Focuses an application whose layouts are already listed, its effects dropped.
--- @param Focus table
--- @param world table
--- @param app string
function M.enter(Focus, world, app)
	Focus.on_focus(app)
	if world.listed ~= nil then world.listed(true) end
	world.listed = nil
	world.take()
end

--- Presses then releases a key.
--- @param Focus table
--- @param code string A key of the world's registry.
function M.tap(Focus, code)
	Focus.on_physical(KEYS[code], 1)
	Focus.on_physical(KEYS[code], 0)
end

--- The evdev code of a key of the world's registry.
--- @param code string
--- @return integer
function M.evdev(code) return KEYS[code] end

--- Runs a body with modules replaced, then puts the real ones back.
--- @param doubles table module name -> double.
--- @param body function
function M.with_modules(doubles, body)
	local saved = {}
	for name, double in pairs(doubles) do
		saved[name] = package.loaded[name] or false
		package.loaded[name] = double
	end
	local ok, err = pcall(body)
	for name, module in pairs(saved) do package.loaded[name] = module or nil end
	if not ok then error(err, 0) end
end

return M
