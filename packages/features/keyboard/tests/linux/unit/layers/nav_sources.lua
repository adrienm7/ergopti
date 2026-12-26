--- tests/unit/keyboard/layers/nav_sources.lua

--- ==============================================================================
--- MODULE: Navigation Layer Source Folder
--- DESCRIPTION:
--- A temporary folder with a tiny physical-key registry, a tiny layer vocabulary
--- and the user's layers.toml, loaded by a fresh copy of the real navigation
--- layer (keyboard/engine/layers/nav_layer.lua).
---
--- FEATURES & RATIONALE:
--- 1. Real Files, Small Data: the module reads its three files from the disk, but
---    from a registry of a few keys, so a test can break exactly one entry.
--- 2. Replaceable Ports: the module keeps the reader, the decoders and the shared
---    loader it found when it was loaded. A case gives its own copy of one.
--- 3. Nothing Leaks: the driver's own modules and logger functions come back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local TableUtil = require("core.text.engine.table_util")

local M = {}

M.MODULE = "keyboard.engine.layers.nav_layer"
M.PORTS = { writer = "core.text.engine.toml_codec.writer", json = "core.text.engine.json",
	toml = "core.text.engine.toml_codec", layers = "layouts.engine.layers.layers" }
M.HEADER = "[_meta]\nschema_version = 1\n[layers.nav.all]\n"

local BRIGHTNESS = "shortcuts.engine.brightness_actions"
local REGISTRY = "/layouts/data/keycodes/physical_keys.json"
local VOCABULARY = "/layouts/data/layer_actions.toml"

local VOCABULARY_TEXT = [[
[_meta]
platforms = ["windows", "macos", "linux"]
modifier_order = ["ctrl", "alt", "shift", "meta", "hyper"]
layers_schema_version = 1
user_file = "layers.toml"
[primary_modifier]
linux = "ctrl"
[call_handlers]
linux = ["brightness_up", "open_menu"]
[parameters.repeat_count]
min = 0
max = 99
platforms = ["linux"]
[actions.brighter]
linux = "call:brightness_up"
[actions.menu]
linux = "call:open_menu"
[actions.up]
all = "keystroke:Home"
repeatable = true
[actions.none]
all = "none"
]]

--- The keys of the tiny registry; a case replaces or adds entries.
local function registry_keys(changes)
	local keys = {
		KeyJ = { kind = "key", evdev = 36 }, KeyK = { kind = "key", evdev = 37 }, KeyL = { kind = "key", evdev = 38 },
		Home = { kind = "key", evdev = 102 }, End = { kind = "key", evdev = 107 },
		ControlLeft = { kind = "key", evdev = 29 }, AltLeft = { kind = "key", evdev = 56 },
		ShiftLeft = { kind = "key", evdev = 42 }, MetaLeft = { kind = "key", evdev = 125 },
		MouseMiddle = { kind = "mouse_button", evdev = 274 },
		WheelUp = { kind = "wheel", axis = "vertical", direction = 1 },
	}
	for name, entry in pairs(changes or {}) do keys[name] = entry end
	return keys
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

--- Runs a case over a fresh folder and a fresh copy of the module.
--- @param options table|nil { keys = registry changes, doubles = { module name -> table } }.
--- @param body function Receives the folder's handle.
function M.with_folder(options, body)
	options = options or {}
	local names = { M.MODULE, BRIGHTNESS }
	for _, name in pairs(M.PORTS) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	local warn, failure = Logger.warn, Logger.error
	local dir = os.tmpname()
	assert(os.remove(dir))
	local quoted = require("core.text.engine.utils_core").shell_quote(dir)
	local ok, problem = pcall(function()
		os.execute("mkdir -p " .. quoted .. "/shared/layouts/data/keycodes " .. quoted .. "/config")
		local source = { shared_root = dir .. "/shared", config_dir = dir .. "/config", warnings = {}, errors = {} }
		source.user_file = source.config_dir .. "/layers.toml"
		write(source.shared_root .. REGISTRY, Json.encode({ keys = registry_keys(options.keys) }))
		write(source.shared_root .. VOCABULARY, VOCABULARY_TEXT)
		--- Writes layers.toml: bindings of the navigation layer, or a whole file.
		function source.bind(lines) write(source.user_file, M.HEADER .. table.concat(lines, "\n") .. "\n") end
		function source.write(text) write(source.user_file, text) end
		function source.remove(path) assert(os.remove(path)) end
		Logger.warn = function(module, message, ...) table.insert(source.warnings, { module, string.format(message, ...) }) end
		Logger.error = function(module, message, ...) table.insert(source.errors, { module, string.format(message, ...) }) end
		for name, double in pairs(options.doubles or {}) do package.loaded[name] = double end
		source.nav = helpers.load_module(M.MODULE)
		function source.load(changes)
			local opts = { shared_root = source.shared_root, config_dir = source.config_dir }
			for key, value in pairs(changes or {}) do opts[key] = value end
			return source.nav.load(opts)
		end
		--- The proof that a loaded layer still matches its files, or nil.
		function source.proof(map, observation)
			return source.nav.capture_source_observation(map, observation, source.shared_root, source.config_dir)
		end
		body(source)
	end)
	Logger.warn, Logger.error = warn, failure
	restore()
	os.execute("rm -rf " .. quoted)
	if not ok then error(problem, 0) end
end

M.REGISTRY, M.VOCABULARY, M.BRIGHTNESS = REGISTRY, VOCABULARY, BRIGHTNESS
M.VOCABULARY_TEXT = VOCABULARY_TEXT

--- A copy of one module with some functions replaced: another port, not the driver's.
--- @param name string Module name.
--- @param changes table|nil
--- @return table double
function M.copy_of(name, changes)
	local double = TableUtil.shallow_copy(require(name))
	for key, value in pairs(changes or {}) do double[key] = value end
	return double
end

return M
