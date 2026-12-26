--- tests/support/keyboard/nav_layer_world.lua

--- ==============================================================================
--- MODULE: Navigation Layer World (macOS)
--- DESCRIPTION:
--- Loads keyboard/engine/layers/nav_layer.lua over files a case scripts and a
--- layer loader that hands back the registry and bindings the case states. The
--- replacements stand before the module is loaded, so it takes them for the
--- genuine ones: a case can state what a damaged layer looks like without
--- writing a layers.toml the real loader would refuse first.
--- ==============================================================================

local M = {}

local helpers  = require("tests.helpers")
local Recorded = require("tests.support.keyboard.recorded_module")

local LAYERS = "layouts.engine.layers.layers"
local LAYER = "keyboard.engine.layers.nav_layer"

M.ROOT = "/shared"
M.REGISTRY_PATH = M.ROOT .. "/layouts/data/keycodes/physical_keys.json"
M.VOCABULARY_PATH = M.ROOT .. "/layouts/data/layer_actions.toml"
M.USER_PATH = "/config/layers.toml"

--- A registry holding two letters, a function key and a mouse button.
function M.registry()
	return { keys = {
		KeyA = { kind = "key", hs = 0, karabiner = { key_code = "a" } },
		KeyB = { kind = "key", hs = 11, karabiner = { key_code = "b" } },
		F1 = { kind = "key", group = "function", hs = 122, karabiner = { key_code = "f1" } },
		Back = { kind = "mouse_button", hs = 3, karabiner = { pointing_button = "button4" } },
	} }
end

--- A layer loader that reads the listed paths, then answers the world's layer.
local function layer_loader(world)
	local loader = {}
	local function read(opts, path)
		-- A loader may carry on after a failed read; the layer must not trust it.
		local ok, err = pcall(opts.read_file, path)
		if not ok and not world.swallow then error(err, 0) end
	end
	function loader.load_context(opts)
		world.contexts = world.contexts + 1
		if world.during_context then world.during_context(opts) end
		for _, path in ipairs(world.shipped) do read(opts, path) end
		opts.json_decode("{}")
		opts.toml_decode("")
		return { registry = world.registry }
	end
	function loader.load_user_file(opts)
		world.user_loads, world.user_opts = world.user_loads + 1, opts
		read(opts, world.user_path)
		opts.toml_decode("")
		return { ok = world.ok, layers = world.layers or { nav = world.bindings }, errors = world.errors,
			written = { nav = world.written }, path = world.result_path }
	end
	function loader.user_file_path() return M.USER_PATH end
	function loader.new_context() return {} end
	function loader.load() return {} end
	function loader.format_resolution(resolution)
		if world.on_format then world.on_format() end
		return tostring(rawget(resolution, "kind")) .. ":" .. tostring(rawget(resolution, "handler"))
	end
	return loader
end

--- Runs a scenario on a fresh module.
--- @param scenario function(layer, world, log)
--- @param prepare function|nil (world, loader) changes made before the module loads.
function M.with(scenario, prepare)
	local world = { registry = M.registry(), bindings = {}, ok = true, errors = {}, written = {},
		shipped = { M.REGISTRY_PATH, M.VOCABULARY_PATH }, user_path = M.USER_PATH, result_path = M.USER_PATH,
		files = {
			[M.REGISTRY_PATH] = { "{}", "ok" }, [M.VOCABULARY_PATH] = { "vocabulary", "ok" }, [M.USER_PATH] = { nil, "absent" },
		}, contexts = 0, user_loads = 0 }
	local loader = layer_loader(world)
	if prepare then prepare(world, loader) end
	local Writer = require("core.text.engine.toml_codec.writer")
	local read_classified = Writer.read_classified
	Writer.read_classified = function(path)
		local file = world.files[path] or { nil, "absent" }
		return file[1], file[2], file[3]
	end
	local ok, err = pcall(Recorded.with, LAYER, { [LAYERS] = loader }, function(layer, log)
		world.load = function(opts) return layer.load(opts or { shared_root = M.ROOT, config_dir = "/config" }) end
		world.loader = loader
		scenario(layer, world, log)
	end)
	Writer.read_classified = read_classified
	if not ok then error(err, 0) end
end

--- Whether a load of the world's layer can be observed, and its key codes.
--- @return table|nil inventory
function M.inventory(layer, world)
	local loaded, observation = world.load()
	helpers.assert_eq(type(loaded.bindings), "table", "the layer itself still loads")
	return layer.capture_configured_inputs(loaded, observation), loaded, observation
end

return M
