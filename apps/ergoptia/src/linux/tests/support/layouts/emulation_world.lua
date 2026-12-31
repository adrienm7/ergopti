--- tests/support/layouts/emulation_world.lua

--- ==============================================================================
--- MODULE: Layout Emulation World
--- DESCRIPTION:
--- layouts/engine/registry/emulation.lua over the shipped layouts and the
--- compiled layout sources of the shared corpus, with one journal of every
--- output in order: the text typed, the characters handed to the character path
--- with the key that typed them, the keys and the chords pressed. World fields
--- are read at each event, so a test changes them between two presses.
--- ==============================================================================

local Paths = require("core.fs.engine.paths")
local Json = require("core.text.engine.json")
local Files = require("core.fs.adapters.file_system")
local FocusWorld = require("tests.support.layouts.game_focus_world")

local M = {}

local MODULE = "layouts.engine.registry.emulation"
local CORPUS = "tests/corpus/layouts/source/"

--- The evdev codes the tests press, by KeyboardEvent.code.
M.KEY = { KeyQ = 16, KeyW = 17, KeyE = 18, KeyD = 32, KeyC = 46, KeyX = 45, KeyA = 30, Backslash = 43, F1 = 59,
	Space = 57, Tab = 15, Enter = 28, Home = 102, PageDown = 109, IntlBackslash = 86, Insert = 110,
	CapsLock = 58, AltRight = 100, Backspace = 14, BracketLeft = 26 }

--- Decodes one shared JSON file.
local function shared_json(rel) return Json.decode(assert(Files.read(Paths.shared(rel)), rel)) end

local PHYSICAL_KEYS = Json.decode_lossless(assert(Files.read(Paths.shared("layouts/data/keycodes/physical_keys.json"))))
local MAC_KEYCODES = shared_json("layouts/data/mac_keycodes.json")

--- A shipped registry layout as the registry hands it over.
--- @param id string
--- @return table|nil source
--- @return string|nil err
function M.shipped(id)
	local root = require("core.text.engine.repo_root").id_from_tree("layouts.registry") .. "/"
	for _, entry in ipairs(shared_json(root .. "index.json").layouts) do
		if entry.id == id then
			return { id = id, text = Files.read(Paths.shared(root .. entry.file)), convention = entry.keycode_convention,
				composer = false, family = entry.family }
		end
	end
	return nil, "no layout " .. id
end

--- The corpus layout with an emulation table on top.
--- @param table_name string|nil A JSON file of the corpus; the emulation fixture when nil.
--- @return function source
function M.composed(table_name)
	local emulation = shared_json(CORPUS .. (table_name or "_generated/emulation.json")).linux
	return function(id)
		return { id = id, text = Files.read(Paths.shared(CORPUS .. "source.keylayout")), convention = "iso",
			composer = true, emulation = emulation }
	end
end

--- The held modifiers of a press as « ctrl+shift+ ».
--- @param mods table
--- @return string
local function held_names(mods)
	local names = {}
	for name, held in pairs(mods) do if held then names[#names + 1] = name .. "+" end end
	table.sort(names)
	return table.concat(names)
end

--- The collaborators M.init takes, over a world.
--- @param world table
--- @return table deps
function M.deps(world)
	local function answer(name) return function() return world[name] end end
	return {
		read_config = answer("config"), now_ms = answer("now"), caps_locked = answer("caps"), is_active = answer("active"),
		typed_text = answer("before"), registry = function() return PHYSICAL_KEYS end,
		keycodes = function() return MAC_KEYCODES end,
		default_for = function(path)
			if world.defaults[path] ~= nil then return world.defaults[path] end
			return require("menu.engine.manifest_reader").default_for(path)
		end,
		source = function(id) return world.source(id) end,
		type_text = function(text) world.log("type:" .. text); return world.typable end,
		dispatch_char = function(char, code) world.log("char:" .. char .. "@" .. tostring(code)) end,
		emit_shortcut = function(char, code, mods)
			world.log("chord:" .. held_names(mods) .. char .. "@" .. code)
			return world.pressable
		end,
		emit_key = function(code, modifiers)
			world.log("key:" .. table.concat(modifiers, "+") .. (#modifiers > 0 and "+" or "") .. code)
			return world.pressable
		end,
		ergopti_family = function() return world.family() end,
		resolve_key = function(char) return world.steps[char] end,
	}
end

--- A started module over a world, its layout loaded.
--- @param layout table The [layout] table.
--- @param changes table|nil World fields to replace.
--- @return table Emulation
--- @return table world
function M.build(layout, changes)
	local world = { journal = {}, config = { layout = layout }, defaults = {}, source = M.shipped, steps = {}, now = 0,
		caps = false, active = true, typable = true, pressable = true, before = "",
		family = function() return "ergopti" end }
	world.log = function(text) world.journal[#world.journal + 1] = text end
	for name, value in pairs(changes or {}) do world[name] = value end
	--- The outputs since the last call.
	world.take = function()
		local taken = table.concat(world.journal, " ")
		world.journal = {}
		return taken
	end
	local Emulation
	FocusWorld.with_modules({ ["core.logger.engine.shim"] = FocusWorld.counting_logger(world) }, function()
		package.loaded[MODULE] = nil
		Emulation = require(MODULE)
	end)
	Emulation.init(M.deps(world))
	world.reloaded = Emulation.reload()
	return Emulation, world
end

--- The corpus layout source, running.
--- @param changes table|nil World fields to replace.
--- @return table Emulation
--- @return table world
function M.build_source(changes)
	local merged = { source = M.composed() }
	for name, value in pairs(changes or {}) do merged[name] = value end
	return M.build({ emulated_layout = "composed", ergopti_base = true }, merged)
end

--- A press of a key as the hook reports it.
--- @param code string
--- @param mods table|nil
--- @param char string|nil What the session layout types there.
--- @return table detail
function M.event(code, mods, char)
	return { code = assert(M.KEY[code], code), mods = mods or {}, char = char, value = 1 }
end

return M
