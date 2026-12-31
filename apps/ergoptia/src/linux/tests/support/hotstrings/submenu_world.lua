--- tests/support/hotstrings/submenu_world.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu World (Linux suite)
--- DESCRIPTION:
--- Draws the Hotstrings submenu with the real shared renderer and manifest over
--- recording owners, so a case reads the rows shown, clicks them and reads what
--- reached each owner, each dialog and the log.
---
--- The translator answers each key with the key itself, so a row is named by
--- the key it shows and no case depends on a catalogue wording.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Doubles = require("tests.support.hotstrings.submenu_owners")

local M = {}

local SOURCE = "hotstrings.ui.menu.hotstrings"

--- Keys whose caption the menu fills with a value.
local FORMATS = {
	["menu.hotstrings.magic_key_prefix"] = "magic ",
	["menu.hotstrings.default_category_prefix"] = "default ",
	["menu.hotstrings.title"] = "Hotstrings",
	["menu.extensions.hotstrings_of"] = "hotstrings of %s",
	["notify.word_expander_prefix"] = "delimiter %s",
	["editor.hotstrings.err_id_exists"] = "%s exists",
}





-- ===============================
-- ===============================
-- ======= 1/ The renderer =======
-- ===============================
-- ===============================

--- The recording translator.
--- @param world table
--- @return table
local function translator(world)
	local i18n = {}
	function i18n.get(key)
		return world.texts[key] or FORMATS[key] or key
	end
	function i18n.section(key) return "§" .. i18n.get(key) end
	function i18n.get_locale() return world.locale end
	function i18n.system_locales() return world.system_locales end
	return i18n
end

--- A logger writing every line into the world.
--- @param world table
--- @return table
local function logger(world)
	local log = {}
	for _, level in ipairs({ "trace", "done", "debug", "info", "start", "success", "warn", "error" }) do
		log[level] = function(tag, format, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	return log
end

--- The shipped manifest, decoded once; each case alters its own copy.
local shipped

--- @param value any
--- @return any copy A deep copy of a decoded document.
local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, item in pairs(value) do out[key] = copy(item) end
	return setmetatable(out, getmetatable(value))
end

--- The shared renderer bound as this driver binds it, over the shipped manifest
--- the case may have altered.
--- @param world table
--- @return table
local function renderer(world, i18n, log)
	local json = require("core.text.engine.json")
	return assert(require("menu.engine.renderer").new({
		platform = "linux",
		manifest_path = function() return require("core.fs.engine.paths").shared("menu/_generated/menu_manifest.json") end,
		json_decode = function(text)
			shipped = shipped or json.decode(text)
			local root = copy(shipped)
			if world.manifest then world.manifest(root) end
			return root
		end,
		i18n = i18n,
		logger = log,
	}))
end





-- ===============================
-- ===============================
-- ======= 2/ Reading rows =======
-- ===============================
-- ===============================

--- The first row of a list whose title is, or starts with, the given text.
--- @param rows table|nil
--- @param title string
--- @return table|nil row
--- @return number|nil index
function M.find(rows, title)
	for index, row in ipairs(rows or {}) do
		if row.title == title then return row, index end
	end
	for index, row in ipairs(rows or {}) do
		if type(row.title) == "string" and row.title:sub(1, #title) == title then return row, index end
	end
	return nil, nil
end

--- The row at a path of titles, failing with the titles that were there.
--- @param rows table
--- @param ... string
--- @return table row
function M.at(rows, ...)
	local row
	for _, title in ipairs({ ... }) do
		row = M.find(rows, title)
		if not row then error("no row '" .. title .. "' among: " .. M.text(rows), 2) end
		rows = row.menu
	end
	return row
end

--- The titles of one level, joined.
--- @param rows table|nil
--- @return string
function M.text(rows)
	local titles = {}
	for index, row in ipairs(rows or {}) do titles[index] = tostring(row.title or row.label) end
	return table.concat(titles, "|")
end

--- The titles of one level as a list.
--- @param rows table|nil
--- @return table
function M.titles(rows)
	local titles = {}
	for index, row in ipairs(rows or {}) do titles[index] = row.title or row.label end
	return titles
end

--- The logged lines of one level.
--- @param world table
--- @param level string
--- @return table texts
function M.logged(world, level)
	local found = {}
	for _, line in ipairs(world.logs) do
		if line.level == level then found[#found + 1] = line.text end
	end
	return found
end





-- =================================
-- =================================
-- ======= 3/ Running a case =======
-- =================================
-- =================================

--- A fresh world: the records every case reads.
--- @return table
local function new_world()
	return { logs = {}, calls = {}, errors = {}, prompts = {}, asks = {}, features = {}, failures = {},
		texts = {}, locale = "en", changes = 0, opened = {}, shown = {} }
end

--- Draws the submenu over recording owners and runs the body with the world.
--- world.build() returns the parent row; world.rows() its submenu.
--- @param setup function|nil setup(world) before the module is loaded.
--- @param body function body(world)
function M.run(setup, body)
	local world = new_world()
	local i18n, log = translator(world), logger(world)
	local modules = Doubles.new(world)
	modules["core.logger.engine.shim"] = log
	modules["core.i18n.engine.i18n"] = i18n
	world.modules = modules
	local previous = rawget(_G, "i18n_safe")
	rawset(_G, "i18n_safe", i18n.get)
	local ok, failure = pcall(Seams.with_modules, modules, function()
		world.renderer = renderer(world, i18n, log)
		modules["menu.engine.manifest_menu"] = world.renderer
		if setup then setup(world) end
		Seams.with_modules({ ["menu.engine.manifest_menu"] = modules["menu.engine.manifest_menu"] }, function()
			-- The setup may have replaced or removed a double.
			Seams.with_modules(modules, function()
				world.module = helpers.fresh_module(SOURCE)
				function world.build() return world.module.build(world.ctx) end
				function world.rows()
					local parent = assert(world.build(), "the menu draws no Hotstrings row")
					return parent.submenu
				end
				body(world)
			end)
		end)
	end)
	rawset(_G, "i18n_safe", previous)
	if not ok then error(failure, 0) end
end

return M
