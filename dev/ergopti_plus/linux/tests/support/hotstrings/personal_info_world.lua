--- tests/support/hotstrings/personal_info_world.lua

--- ==============================================================================
--- MODULE: Personal Info Editor World
--- DESCRIPTION:
--- Loads the personal info bridge over a page owned by one document, a
--- recording personal-information owner and a catalogue reload, where every
--- question the bridge asks can close or change the page as it is answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Recorder = require("tests.support.hotstrings.log_recorder")

local M = {}

M.APP = "personal_info_editor"
M.EPOCH = 7

local BRIDGE = "hotstrings.ui.personal_info_editor.bridge"
local SWAPPED = { BRIDGE, "core.text.engine.json", "core.logger.engine.shim", "core.ui.ui.webview_manager",
	"hotstrings.engine.dynamic.manager", "core.i18n.engine.i18n" }

--- A hook's answer when one is set, else the value.
local function hooked(world, name, value, ...)
	local hook = world.hooks[name]
	if hook then return hook(...) end
	return value
end

local function install_dynamic(world)
	world.dynamic = {
		get_info = function() return { first_name = "Ada" } end,
		capture_info_edit = function()
			world.captures = world.captures + 1
			return hooked(world, "capture", nil) or { capture = world.captures },
				{ first_name = "Captured" }, { p = "first_name" }, "*"
		end,
		save_info = function(values, receipt, current)
			world.saves[#world.saves + 1] = { values = values, receipt = receipt, current = current }
			if world.hooks.save then return world.hooks.save(values, receipt, current) end
			return true, { capture = "saved " .. #world.saves }
		end,
	}
end

local function install_host(world)
	local function evaluate(owned, app, document, code)
		world.pushes[#world.pushes + 1] = { owned = owned, app = app, document = document, code = code }
		return hooked(world, "eval", true)
	end
	world.host = {
		current_epoch = function(app)
			world.asked[#world.asked + 1] = "epoch " .. tostring(app)
			return hooked(world, "epoch", world.epoch)
		end,
		page_current = function(app, epoch)
			world.asked[#world.asked + 1] = "page " .. tostring(app)
			return hooked(world, "page", epoch == world.epoch)
		end,
		document_owner_current = function(owner)
			world.asked[#world.asked + 1] = "current"
			return hooked(world, "current", owner == world.document)
		end,
		document_owner_retained = function(owner)
			world.asked[#world.asked + 1] = "retained"
			return hooked(world, "retained", owner == world.document)
		end,
		eval_js = function(app, code) return evaluate(false, app, nil, code) end,
		eval_owned_js = function(app, document, code) return evaluate(true, app, document, code) end,
		hide = function(app)
			world.hidden[#world.hidden + 1] = app
			return hooked(world, "hide", true)
		end,
	}
end

local function facade(world)
	world.state = {
		dyn_hotstrings = world.dynamic, webview_manager = world.host,
		config = { reload = function()
			world.reloads = world.reloads + 1
			if world.hooks.reload then return world.hooks.reload() end
			return 3, true
		end },
		i18n = { get = function(key) return "T:" .. key end },
		notify_error = function(key) world.notices[#world.notices + 1] = key end,
		on_config_changed = function() world.changed = world.changed + 1 end,
	}
	function world.context_for(document)
		return { app_name = M.APP, epoch = world.epoch, document_owner = document,
			close_owned_window = function() world.closes = world.closes + 1; return true end }
	end
	function world.send(message, context) return world.bridge.on_message(message, world.state, context) end
	--- Opens a fresh document on the current epoch.
	function world.open()
		world.document = {}
		world.context = world.context_for(world.document)
		return world.send({ action = "ready" }, world.context)
	end
	function world.ready(context) return world.send({ action = "ready" }, context or world.context) end
	function world.save(context)
		return world.send({ action = "save", values = { first_name = "Grace" } }, context or world.context)
	end
	function world.cancel(context) return world.send({ action = "cancel" }, context or world.context) end
	--- The decoded argument of the last initData call.
	function world.data()
		local last = world.pushes[#world.pushes]
		return last and Json.decode(last.code:match("window%.initData%((.*)%)$"))
	end
	function world.logged(text) return world.said():find(text, 1, true) ~= nil end
end

--- Loads the bridge in a fresh world, runs `body(world)`, then restores.
--- @param body function
function M.with(body)
	local saved = {}
	for _, name in ipairs(SWAPPED) do saved[name] = package.loaded[name] end
	local world = { epoch = M.EPOCH, hooks = {}, asked = {}, pushes = {}, saves = {}, notices = {}, hidden = {},
		captures = 0, closes = 0, reloads = 0, changed = 0 }
	local ok, problem = xpcall(function()
		local logger, said = Recorder.recorder()
		local debugs = {}
		logger.debug = function(source, format, ...)
			debugs[#debugs + 1] = "debug " .. source .. " " .. format:format(...)
		end
		package.loaded["core.logger.engine.shim"] = logger
		world.said = function() return said() .. "\n" .. table.concat(debugs, "\n") end
		package.loaded["core.text.engine.json"] = { decode = Json.decode, encode = function(value)
			if world.hooks.encode then return world.hooks.encode(value) end
			return Json.encode(value)
		end }
		install_dynamic(world)
		install_host(world)
		facade(world)
		world.bridge = helpers.load_module(BRIDGE)
		body(world)
	end, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = saved[name] end
	if not ok then error(problem, 0) end
end

return M
