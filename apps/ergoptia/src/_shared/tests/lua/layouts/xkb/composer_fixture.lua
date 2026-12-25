--- _shared/tests/lua/layouts/xkb/composer_fixture.lua

--- ==============================================================================
--- MODULE: Composer Fixture
--- DESCRIPTION:
--- The smallest texts the layout composer accepts (a composition, a layout source,
--- their .keylayout, an emulation table and a converter target) and an in-memory
--- environment that records what the composer's operations do, in order. The TOML
--- decoder is a port: here it reads the JSON writing of a source.
--- ==============================================================================

local M = {}

M.FOLDER = "/config/layout_composer/"
M.PATHS = {
	declaration = M.FOLDER .. "composition.json", source = M.FOLDER .. "source.toml", emulation = M.FOLDER .. "emulation.json",
	keylayout = M.FOLDER .. "source.keylayout", target = M.FOLDER .. "target.json",
}

local function json() return require("core.text.engine.json") end

--- Decodes the texts below: throws on a broken one, as the drivers' TOML decoder does.
function M.decode(text) return assert(json().decode(text)) end

--- The [composer] table of the layout defaults, changed as asked.
function M.composer_table(changes)
	local composer = {
		id = "composed", folder = "layout_composer", declaration_file = "composition.json", max_declaration_bytes = 1000,
		source_file = "source.toml", max_source_bytes = 2000, emulation_file = "emulation.json", max_emulation_bytes = 3000,
		keylayout_file = "source.keylayout", target_file = "target.json", max_target_bytes = 4000, family = "own",
	}
	for name, value in pairs(changes or {}) do composer[name] = value end
	return composer
end

--- A one-key .keylayout of the given name and map set.
function M.keylayout(name, map_set)
	return '<?xml version="1.1" encoding="UTF-8"?><keyboard name="' .. name .. '"><layouts><layout first="0" modifiers="m" mapSet="'
		.. map_set .. '"/></layouts><modifierMap id="m" defaultIndex="0"/><keyMapSet id="' .. map_set
		.. '"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet></keyboard>'
end

--- Encodes a table with some fields replaced; `false` removes one.
local function encoded(value, changes)
	for name, change in pairs(changes or {}) do
		if change == false then value[name] = nil else value[name] = change end
	end
	return json().encode(value)
end

function M.declaration(changes)
	return encoded({ schema_version = 1, name = "Mine", keycode_convention = "ansi" }, changes)
end

function M.source(changes)
	return encoded({ format = require("layouts.engine.composer.composer").SOURCE_FORMAT, version = 1, layout = { id = "mine", name = "My source" } }, changes)
end

function M.emulation(changes)
	return encoded({ format = require("layouts.engine.composer.source_emulation").FORMAT, version = 1, layout = "mine", platform = "linux" }, changes)
end

--- The canonical form of a one-key layout, as the target compiler writes it.
function M.canonical(changes)
	local canonical = require("tests.lua.layouts.xkb.xkb_layout_builder").layout({ maps = { [0] = { "a" } }, selects = {} })
	canonical.name = "mine"
	for name, value in pairs(changes or {}) do canonical[name] = value end
	return canonical
end

function M.target(changes)
	return encoded({ format = require("layouts.engine.composer.composer").TARGET_FORMAT, version = 1, platform = "linux", layout = "mine",
		canonical = M.canonical() }, changes)
end

--- Everything a call passed or returned, with its arity.
function M.pack(...) return { n = select("#", ...), ... } end

--- An environment for the operations: files in memory, and every effect in `events`.
--- @param files table|nil path -> text
--- @param changes table|nil Ports replaced; `fail` = { [event] = true } makes one fail.
function M.environment(files, changes)
	local events, state = {}, { files = files or {}, fail = {}, installed = {}, active = "", errors = 0 }
	local function record(event)
		events[#events + 1] = event
		return not state.fail[event]
	end
	local function name_of(path) return (path:gsub("^/config/layout_composer/", "")) end
	local env = {
		max_file_bytes = 5000, platform = "linux", shortcuts = "full", config_dir = "/config/",
		decode_json = M.decode, decode_toml = M.decode,
		exists = function(path) return state.files[path] ~= nil end,
		read = function(path) return state.files[path] or nil end,
		write = function(path, text)
			if not record("write " .. name_of(path)) then return false, "disk full" end
			state.files[path] = text
			return true, nil
		end,
		delete = function(path)
			if not record("delete " .. name_of(path)) then return false end
			state.files[path] = nil
			return true
		end,
		sha256 = function(text, callback)
			if record("digest " .. #text) then callback(string.rep("ab", 32), nil) else callback(nil, "no tool") end
		end,
		sources_env = function()
			return { platform = "linux", composer_id = "composed", installed = {}, local_dir = "/local/", read = function() return nil end,
				sha256 = function() error("nothing to digest") end, log = function() end }
		end,
		active_id = function() return state.active end,
		install = function(entry, text, on_done)
			state.entry, state.text = entry, text
			if record("install " .. entry.id) then on_done(true, state.report) else on_done(false, "install_code", "install detail") end
		end,
		uninstall = function(id, on_done)
			if record("uninstall " .. id) then on_done(true) else on_done(false, "remove_code", "remove detail") end
		end,
		select = function(id, on_done)
			if record("select " .. id) then on_done(true) else on_done(false, "select_code", state.select_detail) end
		end,
		installed = function() return state.installed end,
		log = function(level) if level == "error" then state.errors = state.errors + 1 end end,
	}
	for name, value in pairs(changes or {}) do env[name] = value end
	local Composer = require("layouts.engine.composer.composer")
	env.settings = assert(Composer.settings({ composer = M.composer_table() }))
	return Composer.new(env), state, events
end

return M
