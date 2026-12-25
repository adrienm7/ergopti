--- tests/support/core/ui/builder_native_ports_fixture.lua

--- ==============================================================================
--- MODULE: Recorded Native Ports of the Webview Factory
--- DESCRIPTION:
--- Runs the real webview factory (core/ui/ui/builder.lua) over recorded screens,
--- timers, addresses and a virtual manifest file, for its functions that build
--- no window. Every replaced module, `hs` and io.open are restored afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Ports = require("tests.support.core.ui.window_ports")

local M = {}

local OWNERS = { "core.ui.ui.builder", "core.ui.ui.webview_close_owner", "core.logger.engine.logger",
	"core.fs.engine.paths", "core.timing.engine.deferred_work", "core.ui.adapters.first_paint",
	"core.events.timer_scheduler", "core.fs.adapters.json_codec", "core.ui.adapters.own_window",
	"core.i18n.engine.i18n", "core.i18n.engine.locale", "core.timing.engine.timings" }
M.MANIFEST = "/Shared/ui/apps.manifest.json"


--- Loads the real builder over recorded native ports.
--- @param ports table { new?, defer?, open_url?, screen?, manifest?, masks?, levels?, focused? }
--- @param callback function Receives the builder and the editable record.
function M.with_builder(ports, callback)
	return helpers.with_fresh_modules(OWNERS, function()
		local record = { logs = {}, views = {}, deferred = {}, urls = {}, reads = 0, ports = ports }
		local logger = Ports.logger({ "start", "success", "info", "warn", "error" }, function(level, owner, text)
			helpers.assert_eq(owner, "ui_builder")
			record.logs[#record.logs + 1] = level .. ": " .. text:match("^[^\n]+")
		end)
		record.debugs = {}
		logger.debug = function(owner, format, ...)
			record.debugs[#record.debugs + 1] = owner .. ": " .. string.format(format, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		helpers.provide_timings()
		package.loaded["core.fs.engine.paths"] = { shared = function(path)
			if ports.no_shared then return nil end
			return "/Shared/" .. path
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(seconds, work, label)
			record.deferred[#record.deferred + 1] = { seconds = seconds, work = work, label = label }
			if ports.defer then return ports.defer() end
			return true
		end }
		package.loaded["core.ui.adapters.first_paint"] = { hold = function(view) view.held = true end }
		package.loaded["core.events.timer_scheduler"] = {}
		package.loaded["core.fs.adapters.json_codec"] = { decode = function(text)
			local ok, value = pcall(Json.decode, text)
			if not ok then return nil, value end
			return value, nil
		end }
		package.loaded["core.ui.adapters.own_window"] = { is_webview_focused = function(view)
			record.asked = view
			return ports.focused()
		end }
		package.loaded["core.i18n.engine.i18n"], package.loaded["core.i18n.engine.locale"] = {}, {}
		local previous, real_open = _G.hs, io.open
		_G.hs = {
			webview = { windowMasks = ports.masks or { titled = 32, closable = 64, utility = 128 },
				new = function(frame, options, extra)
					record.asked = { frame, options, extra }
					if ports.new then return ports.new(record) end
					return record.new_view()
				end },
			drawing = { windowLevels = ports.levels or { normal = 0, floating = 3 } },
			urlevent = { openURL = function(url)
				record.urls[#record.urls + 1] = url
				if ports.open_url then return ports.open_url() end
				return true
			end },
			screen = { mainScreen = function() return ports.screen end },
		}
		function record.new_view()
			local view = { calls = {} }
			for _, method in ipairs({ "html", "hide", "delete" }) do
				view[method] = function(_, value)
					view.calls[#view.calls + 1] = method .. (value and " " .. value or "")
					if view.refuse then return view.refuse(method) end
				end
			end
			record.views[#record.views + 1] = view
			return view
		end
		io.open = function(path, mode)
			helpers.assert_eq({ path, mode }, { ports.no_shared and "" or M.MANIFEST, "r" })
			record.reads = record.reads + 1
			if ports.manifest == "raise" then error("open raised", 0) end
			if ports.manifest == nil then return nil end
			record.handles = (record.handles or 0) + 1
			return { read = function(_, what) helpers.assert_eq(what, "*a"); return ports.manifest end,
				close = function() record.handles = record.handles - 1 end }
		end
		local ok, err = xpcall(function() callback(require("core.ui.ui.builder"), record) end, debug.traceback)
		_G.hs, io.open = previous, real_open
		if not ok then error(err, 0) end
		helpers.assert_eq(record.handles or 0, 0, "every opened file is closed")
	end)
end

return M
