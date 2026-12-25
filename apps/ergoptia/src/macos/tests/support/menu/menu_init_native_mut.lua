--- tests/support/menu/menu_init_native_mut.lua

--- ==============================================================================
--- MODULE: Native Doubles for the Menu Controller (mutation campaign)
--- DESCRIPTION:
--- The logger, the hs table and the images the menu controller reads: the log
--- lines are formatted as the real logger does, the menubar item, the canvas and
--- the clock are scripted by the case.
--- ==============================================================================

local M = {}





-- =================================
-- =================================
-- ======= 1/ Native Doubles =======
-- =================================
-- =================================

--- Creates the logger double, which formats like the real one.
function M.logger(w)
	local logger = {
		LEVELS = require("core.logger.engine").LEVELS,
		is_enabled = w.port("Logger.is_enabled", false),
		set_level = w.port("Logger.set_level"),
	}
	for _, level in ipairs({ "trace", "debug", "info", "warn", "error", "start", "success", "done", "evidence" }) do
		logger[level] = function(tag, template, ...)
			local text = select("#", ...) > 0 and string.format(template, ...) or template
			w.logs[#w.logs + 1] = level .. " " .. tostring(tag) .. ": " .. tostring(text)
		end
	end
	return logger
end

--- Creates the hs double: a menubar item, a canvas and a scripted clock.
function M.hs(w)
	local function method(name)
		local port = w.port(name)
		return function(_, ...) return port(...) end
	end
	w.menubar = {
		setIcon = method("menubar.setIcon"),
		setTitle = method("menubar.setTitle"),
		setTooltip = method("menubar.setTooltip"),
	}
	w.epoch = 1000
	return {
		configdir = "/hs",
		reload = w.port("hs.reload"),
		menubar = { new = w.port("hs.menubar.new", function() return w.menubar end) },
		canvas = { new = w.port("hs.canvas.new", function()
			w.canvas = {
				imageFromCanvas = function() return w.rendered end,
				delete = method("canvas.delete"),
			}
			return w.canvas
		end) },
		timer = {
			secondsSinceEpoch = function()
				w.epoch = w.epoch + (w.tick or 0.25)
				return w.epoch
			end,
			absoluteTime = function() return w.absolute or 7000000000 end,
			doAfter = w.port("hs.timer.doAfter", function() return { stop = function() end } end),
		},
	}
end

--- Creates an image double as hs.image exposes it.
--- @param w table World.
--- @param name string Journal prefix.
--- @param width number|nil Width, nil for an image without a size method.
--- @param height number|nil Height, the width when absent.
--- @return table image
function M.image(w, name, width, height)
	local set_size = w.port(name .. ".setSize")
	local image = { name = name, setSize = function(_, size) return set_size(size) end }
	if width then image.size = function() return { w = width, h = height or width } end end
	return image
end

return M
