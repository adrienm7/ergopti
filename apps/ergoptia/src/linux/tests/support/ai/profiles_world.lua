--- tests/support/ai/profiles_world.lua

--- ==============================================================================
--- MODULE: Profiles World
--- DESCRIPTION:
--- Loads ai/engine/settings/profiles.lua over a fake preference store, a fake
--- inventory constructor and a fake prediction engine, with the real bridge
--- resolving the addresses. The doubles stay installed for the whole case.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("settings._generated.keys").KEY
local RecordingLogger = require("tests.support.ai.engine.runtime.recording_logger")

local M = {}

M.NAME = "ai.engine.settings.profiles"
M.PREFERENCES = "ai.engine.preferences"
M.ENGINE = "ai.engine.prediction.engine"
M.BRIDGE = "ai.engine.bridge"

--- The preference store: what it holds, what it was asked, how it answers.
--- @param world table
--- @return table preferences
local function preferences_port(world)
	return {
		get_many = function(paths)
			if world.on_read then world.on_read() end
			local values = {}
			for _, path in ipairs(paths) do values[path] = world.stored[path] end
			return values
		end,
		set = function(key, value)
			world.writes[#world.writes + 1] = { key = key, value = value }
			return world.accept
		end,
		set_many = function(values, source, admission)
			world.guarded[#world.guarded + 1] = { values = values, source = source, admission = admission }
			return world.accept
		end,
		mark_config_read = function(document, path, mark)
			world.marks[#world.marks + 1] = { document = document, path = path, mark = mark }
		end,
	}
end

--- One inventory whose projections name the method that answered.
--- @param world table
--- @param context table What the constructor received.
--- @return table inventory
local function new_inventory(world, context)
	if world.on_construct then world.on_construct(context) end
	local inventory = { context = context, cancel_answer = true, pending_answer = false, calls = {} }
	for _, name in ipairs({ "get", "peek", "refresh", "refresh_after_mutation" }) do
		inventory[name] = function()
			inventory.calls[#inventory.calls + 1] = name
			return { name }
		end
	end
	function inventory.peek_status() return { "peek_status" }, true, inventory end
	function inventory.cancel()
		inventory.calls[#inventory.calls + 1] = "cancel"
		return inventory.cancel_answer
	end
	function inventory.pending() return inventory.pending_answer end
	world.inventories[#world.inventories + 1] = inventory
	return inventory
end

--- Declares a case over a fresh module.
--- @param name string
--- @param doubles table Module name to double; false makes the module unavailable.
--- @param body function Receives (world); world.load() returns the module.
function M.case(name, doubles, body)
	helpers.it(name, function()
		local world = { stored = { [Keys.LLM_MODELS_OLLAMA] = "stored-model", [Keys.LLM_ENABLED] = true },
			accept = true, writes = {}, guarded = {}, marks = {}, inventories = {} }
		world.engine = { capture_runtime_response = function() end, runtime_response_current = function() end }
		local modules = {
			[M.PREFERENCES] = preferences_port(world),
			[M.ENGINE] = world.engine,
			["ai.engine.local_servers.model_inventory"] = { new = function(context) return new_inventory(world, context) end },
			["core.logger.engine.shim"] = RecordingLogger.attach(world),
		}
		for module, double in pairs(doubles) do modules[module] = double end
		local loaded, preload = { [M.NAME] = package.loaded[M.NAME] }, {}
		local function install(module, double)
			package.loaded[module] = double or nil
			package.preload[module] = not double and function() error("unavailable: " .. module, 0) end or preload[module]
		end
		for module, double in pairs(modules) do
			loaded[module], preload[module] = package.loaded[module] or false, package.preload[module]
			install(module, double)
		end
		world.install = install
		function world.load() return helpers.load_module(M.NAME) end
		--- Loads and initializes the module, then returns it with its inventory.
		function world.open(options)
			local profiles = world.load()
			helpers.assert_eq(profiles.init(options), true)
			return profiles, world.inventories[#world.inventories]
		end
		local ok, err = pcall(body, world)
		for module in pairs(modules) do
			package.loaded[module], package.preload[module] = loaded[module] or nil, preload[module]
		end
		package.loaded[M.NAME] = loaded[M.NAME]
		if not ok then error(err, 0) end
	end)
end

return M
