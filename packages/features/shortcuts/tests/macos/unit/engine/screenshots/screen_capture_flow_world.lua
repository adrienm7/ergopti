--- tests/unit/shortcuts/engine/screenshots/screen_capture_flow_world.lua

--- ==============================================================================
--- MODULE: Screen Capture Flow World
--- DESCRIPTION:
--- Loads the real capture gate and verdict rules against a scripted screen
--- adapter, file system and recording logger and notifier.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = {
	"platform.system.screen_capture",
	"core.fs.adapters.file_system",
	"core.ui.engine.notifications",
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"shortcuts.engine.actions.screen_capture_flow",
	"onboarding.ui.permission_dialog.assistant",
}

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- Runs one scenario with every capture boundary scripted.
--- @param opts table Scripted answers; read at call time, so a scenario may change them.
--- @param scenario function Receives (flow, fixture).
function M.run(opts, scenario)
	helpers.with_fresh_modules(MODULES, function()
		local f = { events = {}, logs = {}, notices = {}, resets = {}, copies = {}, opts = opts }
		local function event(name) f.events[#f.events + 1] = name end

		local logger = {}
		for _, level in ipairs(LEVELS) do
			logger[level] = function(tag, message, ...)
				f.logs[#f.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "tr:" .. key end }
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(title, body, kind, on_click)
				if opts.notify_raises then error("notifier down") end
				f.notices[#f.notices + 1] = { title = title, body = body, kind = kind, click = on_click }
				event("notice")
				return true
			end,
		}
		if opts.assistant ~= false then
			package.loaded["onboarding.ui.permission_dialog.assistant"] = opts.assistant or {
				open = function(o)
					event("assistant:" .. o.focus .. ":" .. o.start)
					return true
				end,
			}
		end
		package.loaded["core.fs.adapters.file_system"] = {
			classify_no_follow = function()
				if opts.classify_raises then error("stat exploded") end
				return opts.attributes, opts.status, opts.status_detail
			end,
		}
		package.loaded["platform.system.screen_capture"] = {
			permission_state = function() return opts.granted, opts.query_detail end,
			bundle_id = function()
				if opts.no_bundle then return nil, "no bundle here" end
				return "fr.example.runtime"
			end,
			reset_permission = function(bundle_id, on_done)
				event("reset:" .. bundle_id)
				f.resets[#f.resets + 1] = on_done
				if opts.reset_starts == nil then return true end
				return opts.reset_starts
			end,
			request_permission = function()
				event("prompt")
				if opts.prompt_refused then return false, "prompt refused here" end
				return true
			end,
			open_permission_settings = function()
				event("settings")
				if opts.settings_refused then return false, "open refused here" end
				return true
			end,
			clipboard_change_count = function() return opts.count, opts.count_detail end,
			clipboard_has_image = function() return opts.has_image end,
			copy_image_file_to_clipboard = function(path, authorized)
				f.copies[#f.copies + 1] = { path = path, authorized = authorized }
				return opts.copied, opts.copy_detail
			end,
		}

		--- Returns the joined log lines of one level.
		function f.log(level)
			local lines = {}
			for _, entry in ipairs(f.logs) do
				if entry.level == level then lines[#lines + 1] = entry.text end
			end
			return table.concat(lines, "\n")
		end

		scenario(require("shortcuts.engine.actions.screen_capture_flow"), f)
	end)
end

return M
