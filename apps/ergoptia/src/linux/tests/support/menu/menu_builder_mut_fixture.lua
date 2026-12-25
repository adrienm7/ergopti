--- tests/support/menu/menu_builder_mut_fixture.lua

--- ==============================================================================
--- MODULE: Tray Root Assembly And Header Admission (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu builder mutation tests.
--- ==============================================================================

local doubles = require("tests.support.menu.menu_mut_doubles")

local ABSENT = doubles.ABSENT

local LOG = "menu.ui.builder.builder"

local ROOT_PATH = assert(package.searchpath("menu.ui.builder.builder", package.path))

-- Declared row id -> section module, written from the tray's order.
local SECTIONS = {
	keyboard_layout = "layouts.ui.menu.layouts",
	ergopti_studio = "menu.ui.ergopti_studio",
	typing_trainer = "menu.ui.typing_trainer",
	keyboard_map = "menu.ui.keyboard_map",
	hotstrings = "hotstrings.ui.menu.hotstrings",
	llm = "ai.ui.menu.llm",
	agent = "ai.ui.menu.agent",
	metrics = "metrics.ui.menu.metrics",
	shortcuts = "shortcuts.ui.menu.shortcuts",
	tap_holds = "tap_hold.ui.menu_tap_holds",
	gestures = "gestures.ui.menu.gestures",
	apps = "apps.ui.menu.apps",
	configuration = "settings.ui.menu.configuration",
	language = "settings.ui.menu.language",
	about = "updater.ui.menu_about",
	suspend = "menu.ui.builder.suspend",
	reload = "menu.ui.builder.reload",
	quit = "menu.ui.builder.quit",
	debug = "diagnostics.ui.menu_debug",
}

--- One header declaration as the manifest ships it.
local function header_record(kind, id, key)
	return { type = kind, id = id, i18n = key, caption_getter = "linux_tray_version", caption_layout = "prefix",
		caption_joiner = " — ", platforms = { "linux" }, unavailable = "hide" }
end

--- A manifest, renderer and section doubles.
--- @return table world
local function new_world()
	local world = { trace = {}, builds = {}, translations = {}, version = "3.4.5", status_rows = {} }
	world.root = {
		linux_tray_active_header = { header_record("label", "linux_tray_active_header", "h.active") },
		linux_tray_paused_header = { header_record("command", "linux_tray_resume", "h.paused") },
		top_level = { { id = "hotstrings" }, { id = "---", platforms = { "linux" } }, { id = "quit" }, { id = "debug" } },
	}
	world.arrays = setmetatable({}, { __index = function(_, key) return world.root[key] end })
	--- Records one renderer read, then runs the hook armed at that position.
	local function note(entry)
		world.trace[#world.trace + 1] = entry
		if world.at == #world.trace then world.at_hook(world) end
		if world.on and world.on[entry] then world.on[entry](world) end
	end
	world.facade = {
		get_root = function() note("root"); return world.root end,
		get_array = function(key) note("array"); return world.arrays[key] end,
		template_rows = function(key, commands, getters)
			note("template")
			world.header_menu, world.commands = key, commands
			local version = getters.linux_tray_version()
			if key == "linux_tray_paused_header" then
				world.projected = { label = version .. " paused", action = commands.linux_tray_resume }
			else
				world.projected = { label = version, disabled = true }
			end
			if world.projection then return world.projection(world) end
			return { world.projected }
		end,
		command_row = function() end,
		top_level_separator_receiver = function()
			note("factory")
			if world.factory then return world.factory(world) end
			return function(row)
				if row == "current" then
					note("current")
					return not world.stale
				end
				note("separator")
				if world.no_boundary then return nil end
				return { separator = true, of = row }
			end, world.root.top_level
		end,
		render_rows = function(rows, key)
			note("render")
			world.rendered_key = key
			return rows
		end,
	}
	return world
end

--- Loads the tray root afresh over one world and runs the body with it.
--- @param world table
--- @param body function (Builder, world, lines)
local function with_root(world, body)
	local logger, lines = doubles.logger()
	local modules = {
		["core.logger.engine.shim"] = logger,
		["updater.engine.version"] = { VERSION = world.version },
		["menu.engine.manifest_menu"] = world.facade or ABSENT,
		["menu.ui.builder.component_status_rows"] = { build = function()
			world.status_asked = (world.status_asked or 0) + 1
			return world.status_rows
		end },
		["core.i18n.engine.i18n"] = { get = function(key) return world.translations[key] end },
	}
	for id, name in pairs(SECTIONS) do
		modules[name] = {
			build = function(ctx)
				world.builds[#world.builds + 1] = { id = id, ctx = ctx }
				world.trace[#world.trace + 1] = "build:" .. id
				if world.at == #world.trace then world.at_hook(world) end
				if world.on and world.on["build:" .. id] then world.on["build:" .. id](world) end
				return { label = id }
			end,
		}
	end
	modules["updater.ui.menu_about"]._about_update_rows = "update rows"
	doubles.with_modules(modules, function()
		local previous = rawget(_G, "i18n_safe")
		local ok, err = pcall(function() body(assert(loadfile(ROOT_PATH))(), world, lines) end)
		rawset(_G, "i18n_safe", previous)
		if not ok then error(err, 0) end
	end)
end

--- The labels of a built tree, a boundary shown as "---".
local function labels(rows)
	local out = {}
	for _, row in ipairs(rows) do out[#out + 1] = row.separator and "---" or row.label end
	return table.concat(out, ",")
end

--- Builds once and returns the labels plus the log.
local function build(world, ctx)
	local result, log
	with_root(world, function(Builder, _, lines)
		result = Builder.build(ctx or {})
		log = lines
	end)
	return result, log
end

local FIELDS = { "top_level_separator_receiver", "render_rows", "get_array", "get_root", "template_rows",
	"command_row" }

local M = {}
M.ABSENT = ABSENT
M.LOG = LOG
M.SECTIONS = SECTIONS
M.new_world = new_world
M.with_root = with_root
M.labels = labels
M.build = build
M.FIELDS = FIELDS

return M
