--- tests/support/layouts/layout_menu_fixture.lua

--- ==============================================================================
--- MODULE: Layout Submenu Fixture (Linux)
--- DESCRIPTION:
--- Loads layouts/ui/menu/layouts.lua over a manifest renderer that only records
--- what the menu hands it, and over scripted collaborators, so each provider,
--- command and group builder can be driven alone.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "layouts.ui.menu.layouts"

--- Appends a call's arguments to a list and answers a value.
--- @param list table
--- @param answer any
--- @return function
local function recording(list, answer)
	return function(...)
		list[#list + 1] = { ... }
		return answer
	end
end

--- The manifest renderer double.
--- @param world table
--- @return table
local function renderer(world)
	return {
		group_receiver = function()
			if world.no_group then return nil end
			return function(rows, options) return { rows = rows, options = options } end
		end,
		build = function(key, category, _, builders, ctx, providers)
			world.categories = world.categories or {}
			world.categories[key] = category
			if key == "layout_menu" then
				world.builders, world.ctx, world.providers = builders, ctx, providers
				return { "root rows" }
			end
			return { key }
		end,
		template_rows = function(frame, commands, state, lists)
			return { frame = frame, commands = commands, state = state, lists = lists }
		end,
		native_child_rows = function(rendered)
			if world.unconvertible then return nil end
			return { "converted", rendered[1] }
		end,
	}
end

--- Runs a body with the menu loaded over doubles, restoring every module after.
--- @param settings table|nil World fields; `stubs` maps module names to doubles.
--- @param body function Receives the world.
local function with_menu(settings, body)
	local world = { shown = {}, errors = 0, redraws = 0, asked = {} }
	for key, value in pairs(settings or {}) do world[key] = value end
	local stubs = { ["menu.engine.manifest_menu"] = renderer(world),
		["menu.ui.builder.dialogs"] = { show_error = recording(world.shown),
			prompt_text_async = recording(world.asked, true) } }
	for name, stub in pairs(world.stubs or {}) do stubs[name] = stub end
	local saved, names = {}, { MODULE }
	for name in pairs(stubs) do names[#names + 1] = name end
	for _, name in ipairs(names) do saved[name], package.loaded[name] = package.loaded[name], stubs[name] end
	local Logger = require("core.logger.engine.shim")
	local real_error, real_safe = Logger.error, rawget(_G, "i18n_safe")
	Logger.error = function() world.errors = world.errors + 1 end
	rawset(_G, "i18n_safe", function(key) return (world.texts or {})[key] or key end)
	local ok, err = pcall(function()
		world.menu = require(MODULE)
		body(world)
	end)
	Logger.error = real_error
	rawset(_G, "i18n_safe", real_safe)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	helpers.assert_true(ok, tostring(err))
end

--- A menu context counting its redraws.
--- @param world table
--- @param extra table|nil
--- @return table
local function menu_context(world, extra)
	local ctx = { on_menu_changed = function() world.redraws = world.redraws + 1 end }
	for key, value in pairs(extra or {}) do ctx[key] = value end
	return ctx
end

--- Builds the submenu and returns the command registry it rendered with.
--- @param world table
--- @param extra table|nil Context fields.
--- @return table commands
--- @return table result What the submenu answered.
local function build(world, extra)
	local result = world.menu.build(menu_context(world, extra))
	return world.ctx and world.ctx.commands, result
end

return { build = build, recording = recording, with_menu = with_menu }
