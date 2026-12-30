--- tests/support/hotstrings/menu_world/management.lua

--- ==============================================================================
--- MODULE: Hotstring Menu World — Parameters
--- DESCRIPTION:
--- The parameter menu over the menu desk: its submenus by caption, one refused
--- renderer frame, and every line the menu logs, with its level and module.
--- ==============================================================================

local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local M = {}
local PREFIX = "menu.hotstrings."

local function capture(logged)
	local Logger = require("core.logger.engine.logger")
	local originals = {}
	for _, level in ipairs({ "error", "warn", "info" }) do
		originals[level] = Logger[level]
		Logger[level] = function(module, format, ...)
			logged[#logged + 1] = { level = level, module = module, text = string.format(format, ...) }
		end
	end
	return function()
		for level, original in pairs(originals) do Logger[level] = original end
	end
end

--- Runs `body(world)` over a fresh desk, with the log captured.
--- @param body function
function M.run(body)
	Desk.run(function(desk, ctx)
		local logged = {}
		local restore = capture(logged)
		local w = { desk = desk, ctx = ctx, km = desk.keymap, logged = logged }

		-- The magic key row is refused while its caption echoes its key.
		desk.formats["menu.hotstrings.magic_key_prefix"] = "menu.hotstrings.magic_key_prefix "

		--- The built parameter rows, or nil when the menu refuses to be drawn.
		function w.build()
			local built = require("hotstrings.ui.menu.management").build_management(ctx)
			return built and built.menu
		end
		--- The rows of one parameter submenu.
		function w.submenu(name) return Rows.get(w.build(), PREFIX .. name).menu end
		--- Every logged text of one level, as one string.
		function w.text(level)
			local lines = {}
			for _, line in ipairs(logged) do
				if line.level == level then lines[#lines + 1] = line.text end
			end
			return table.concat(lines, "\n")
		end

		local ok, err = xpcall(body, debug.traceback, w)
		restore()
		if not ok then error(err, 0) end
	end)
end

--- Makes one renderer template answer nothing.
--- @param name string Manifest key.
function M.refuse_template(name)
	local Manifest = require("menu.engine.manifest_menu")
	local original = Manifest.template_rows
	Manifest.template_rows = function(key, ...)
		if key == name then return nil end
		return original(key, ...)
	end
end

return M
