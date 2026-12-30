--- tests/support/ai/ui/agent_rows_world.lua

--- ==============================================================================
--- MODULE: AI Agent Tray Rows World
--- DESCRIPTION:
--- A recording settings owner, engine and dialogs around a private copy of the
--- agent rows, built through the real manifest renderer.
--- ==============================================================================

local M = {}

local SWAPPED = { "ai.engine.settings.agent_settings", "ai.ui.menu.agent_rows", "platform.focus.window_info",
	"platform.system.notifier" }

--- Builds a fake settings owner and runs a body against a private rows module.
function M.with(body)
	local previous = {}
	for _, name in ipairs(SWAPPED) do previous[name] = package.loaded[name] end
	local preload = package.preload["platform.focus.window_info"]
	local w = { spec = { system1 = "cloud|m1", system2 = "" }, apps = { "editor" }, mode = "action",
		sets = {}, stored_apps = {}, redraws = 0, windows = {}, prompts = {}, errors = {}, modes = {}, notices = {},
		accept = true, opened = true, last = "term", resolved = {} }
	w.settings = {
		get_spec = function(system) return w.spec[system] end,
		set_spec = function(system, value)
			w.sets[#w.sets + 1] = { system, value }
			if w.accept == true then w.spec[system] = value end
			return w.accept
		end,
		is_valid_spec = function(value) return not value:find("bad", 1, true) end,
		resolve = function(system) return w.resolved[system] end,
		backend_choices = function()
			return { { value = "cloud", label = "Cloud" }, { value = "local", label = "Local" } }
		end,
		get_disabled_apps = function() return { unpack(w.apps) } end,
		set_disabled_apps = function(list)
			w.stored_apps[#w.stored_apps + 1] = list
			if w.accept == true then w.apps = list end
			return w.accept
		end,
		get_mode = function() return w.mode end,
	}
	package.loaded["ai.engine.settings.agent_settings"] = w.settings
	package.loaded["platform.focus.window_info"] = { getAll = function() return w.windows end }
	package.loaded["platform.system.notifier"] = { send = function(message, options)
		w.notices[#w.notices + 1] = { message = message, level = options.level }
		return true
	end }
	package.loaded["ai.ui.menu.agent_rows"] = nil
	w.module = require("ai.ui.menu.agent_rows")
	w.llm = {
		get_agent_last_app = function() return w.last end,
		set_agent_mode = function(id) w.modes[#w.modes + 1] = id; return w.mode_answer end,
	}
	w.dialogs = {
		prompt = function(title, text, initial, hidden, choices, on_answer)
			w.prompts[#w.prompts + 1] = { title = title, text = text, initial = initial, hidden = hidden,
				choices = choices, answer = on_answer }
			return w.opened
		end,
		error = function(text) w.errors[#w.errors + 1] = text end,
	}
	function w.build(ctx)
		ctx = ctx or { llm = w.llm, on_menu_changed = function() w.redraws = w.redraws + 1 end }
		local row = w.module.build(ctx, w.dialogs)
		if row then
			w.menu = row.submenu
			w.mode_row, w.system1, w.system2, w.excluded = w.menu[1], w.menu[3], w.menu[4], w.menu[6]
		end
		return row
	end
	local ok, err = xpcall(function() body(w) end, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = previous[name] end
	package.preload["platform.focus.window_info"] = preload
	if not ok then error(err, 0) end
end

return M
