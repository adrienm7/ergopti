--- tests/support/metrics/readout_world.lua

--- ==============================================================================
--- MODULE: Speed Readout World
--- DESCRIPTION:
--- The floating speed widget over a recording window, a saved-place store and
--- the statistics settings, all in memory, with the real shared drawing rules.
--- ==============================================================================

local M = {}

local World = require("tests.support.metrics.module_world")
local Keys = require("settings._generated.keys").KEY

M.PATHS = {
	widget_visible = Keys.METRICS_WPM_WIDGET_VISIBLE, widget_colors = Keys.METRICS_WPM_WIDGET_COLORS,
	widget_graph = Keys.METRICS_WPM_WIDGET_GRAPH, tray_visible = Keys.METRICS_WPM_MENUBAR_VISIBLE,
	tray_colors = Keys.METRICS_WPM_MENUBAR_COLORS,
}

--- The statistics settings in memory.
local function settings(world, values)
	local stored = {}
	for name, path in pairs(M.PATHS) do
		stored[path] = values[name]
		if stored[path] == nil then stored[path] = name:find("visible") == nil end
	end
	world.settings = stored
	return {
		admit = function() return not world.held end,
		snapshot = function()
			local out = {}
			for key, value in pairs(stored) do out[key] = value end
			return out
		end,
		set = function(path, value)
			if world.refuse_save then return false end
			stored[path] = value
			return true
		end,
	}
end

local function storage(world, initial)
	world.stored = {}
	for key, value in pairs(initial) do world.stored[key] = value end
	return {
		get = function(key, default)
			local value = world.stored[key]
			if value == nil then return default end
			return value
		end,
		set_many = function(updates, deletions)
			if world.refuse_store then return world.refuse_store() end
			for key, value in pairs(updates) do world.stored[key] = value end
			for _, key in ipairs(deletions or {}) do world.stored[key] = nil end
			return true
		end,
	}
end

local function window(world, spec)
	local surface = {
		is_available = function() return world.available ~= false end,
		screen_frame = function() return world.screen end,
		work_area = function() return world.work end,
		monitor_frames = function() return world.monitors or { world.screen } end,
		is_dragging = function() return world.dragging == true end,
		draw = function(frame, x, y)
			world.drawn[#world.drawn + 1] = { frame = frame, x = x, y = y }
			if world.draw then return world.draw() end
			return true
		end,
		hide = function()
			world.hides = world.hides + 1
			if world.hide then return world.hide() end
			return true
		end,
		on_moved = function(fn) world.moved = fn end,
		on_edit_press = function(fn) world.press = fn end,
		on_resize = function(fn) world.resize = fn end,
	}
	for _, name in ipairs(spec.without or {}) do surface[name] = nil end
	return surface
end

--- Runs body over a fresh widget.
--- @param spec table { settings, place, without, keep_stopped, doubles }
--- @param body function body(world, widget, lines)
function M.widget(spec, body)
	local world = { drawn = {}, hides = 0, screen = { x = 0, y = 0, w = 1000, h = 800 } }
	local doubles = {
		["metrics.engine.preferences"] = settings(world, spec.settings or {}),
		["core.fs.adapters.storage"] = storage(world, spec.place or {}),
		["core.ui.ui.tooltip.preview"] = { is_visible = function() return world.preview == true end },
		["core.ui.ui.tooltip.llm"] = { is_showing = function() return world.suggestion == true end },
		["hotstrings.engine.catalogue.config"] = { resolve = function(group)
			world.group = group
			return world.group_style
		end },
	}
	for name, value in pairs(spec.doubles or {}) do doubles[name] = value end
	World.with(doubles, { "metrics.ui.wpm.widget" }, function(lines)
		local widget = require("metrics.ui.wpm.widget")
		widget._set_surface(window(world, spec))
		if not spec.keep_stopped then assert(widget.start()) end
		body(world, widget, lines)
	end)
end

--- Live statistics of a burst of typing at `now`.
function M.typing(wpm, now, source)
	return { wpm = wpm, last_input_time = now,
		source_holds = source and { { source = source, variant = source, time = now } } or {} }
end

--- A panel that records its items and what is sent to each.
local function panel(world)
	return {
		new_item = function(id, icon, items)
			if world.no_item then return nil end
			world.items[#world.items + 1] = { id = id, icon = icon, items = items }
			return { index = #world.items }
		end,
		update_item = function(handle, opts)
			local copy = {}
			for key, value in pairs(opts) do copy[key] = value end
			world.updates[#world.updates + 1] = { index = handle and handle.index, opts = copy }
			if world.update then return world.update(opts) end
			return true
		end,
		remove_item = function(handle)
			world.removed[#world.removed + 1] = handle.index
			if world.remove then return world.remove() end
			return true
		end,
	}
end

--- Runs body over a fresh panel readout whose icons are not really painted.
--- @param spec table { settings, keep_stopped, keep_painter, doubles, without }
--- @param body function body(world, readout, lines)
function M.readout(spec, body)
	local world = { items = {}, updates = {}, removed = {}, painted = {}, commands = {} }
	local doubles = {
		["metrics.engine.preferences"] = settings(world, spec.settings or {}),
		["core.ui.ui.tooltip.preview"] = { is_visible = function() return world.preview == true end },
		["core.ui.ui.tooltip.llm"] = { is_showing = function() return false end },
		["hotstrings.engine.catalogue.config"] = { resolve = function() return nil end },
		["settings.engine.paths"] = { data = function(name) return "/data/" .. name end },
		["core.process.adapters.shell_runner"] = {
			quote = function(text) return "'" .. text .. "'" end,
			run = function(command)
				world.commands[#world.commands + 1] = command
				return world.no_folder ~= true
			end,
		},
	}
	for name, value in pairs(spec.doubles or {}) do doubles[name] = value end
	World.with(doubles, { "metrics.ui.wpm.widget", "metrics.ui.wpm.tray_readout" }, function(lines)
		local readout = require("metrics.ui.wpm.tray_readout")
		local tray = panel(world)
		for _, name in ipairs(spec.without or {}) do tray[name] = nil end
		readout._set_tray(tray)
		if not spec.keep_painter then
			readout._set_painter(function(frame, path)
				world.painted[#world.painted + 1] = { frame = frame, path = path }
				if world.paint then return world.paint() end
				return true
			end)
		end
		if not spec.keep_stopped then assert(readout.start()) end
		body(world, readout, lines)
	end)
end

return M
