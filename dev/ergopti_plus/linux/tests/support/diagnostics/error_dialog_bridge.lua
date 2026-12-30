--- tests/support/diagnostics/error_dialog_bridge.lua

--- ==============================================================================
--- MODULE: Error Window Bridge Harness (Linux)
--- DESCRIPTION:
--- Loads the real error window bridge over recording collaborators, with the
--- helpers its edge tests share.
--- ==============================================================================

local helpers = require("tests.helpers")

local BRIDGE = "diagnostics.ui.error_dialog"
local SETTING = "script.show_error_dialog"

--- Reads one shared document.
--- @param relative string Path under _shared/.
--- @return table
local function shared_document(relative)
	local file = assert(io.open(helpers.driver_root() .. "/../_shared/" .. relative, "rb"))
	local value = require("core.text.engine.json").decode(file:read("*a"))
	assert(file:close())
	return value
end

--- The recording state one test reads and scripts.
local function new_context()
	return { deferred = {}, shown = {}, hidden = {}, pushed = {}, performed = {}, notified = {}, logs = {},
		snapshots = {}, edits = {}, cancels = 0, epoch = nil, now = 0, default = true, daemon = { marker = "daemon" } }
end

--- The recording window manager.
local function window_stub(c)
	return {
		current_epoch = function(app) assert(app == "error_dialog"); return c.epoch end,
		show = function(app, locale)
			c.shown[#c.shown + 1] = { app, locale }
			if c.on_show then return c.on_show() end
			c.epoch = (c.epoch or 0) + 1
			return true
		end,
		hide = function(app, epoch)
			c.hidden[#c.hidden + 1] = { app, epoch }
			if c.refuse_hide then return false end
			c.epoch = nil
			return true
		end,
		eval_js = function(app, js) c.pushed[#c.pushed + 1] = { app, js }; return true end,
		get_daemon_state = function() return c.daemon end,
	}
end

--- The configuration and the snapshot the diagnostics bridge provides.
local function healthcheck_stub(c)
	local schema = require("diagnostics.engine.healthcheck.snapshot").load_config(function(path)
		return helpers.driver_root() .. "/../_shared/" .. path
	end).schema
	return {
		DRIVER = "linux",
		config = function()
			return { redaction = shared_document("diagnostics/data/redaction.json"), schema = schema,
				templates = shared_document("diagnostics/data/issue_templates.json"),
				repository = shared_document("updater/data/defaults.json").github }
		end,
		build_snapshot = function(...)
			c.snapshots[#c.snapshots + 1] = { n = select("#", ...), ... }
			if c.on_snapshot then c.on_snapshot() end
			return { driver = "linux", generated_at = "2026-09-24T08:15:02Z", probes = {},
				sections = { versions = { ergopti_version = "2.1.0" }, system = { os = "Fedora Linux 41" },
					issues = { warn_count = 0, err_count = 1, recent = {} },
					paths = { errors_today = "/logs/errors.log" } } }
		end,
	}
end

--- Every collaborator of the bridge, recording into c.
local function collaborators(c)
	return {
		["core.ui.ui.webview_manager"] = window_stub(c),
		["diagnostics.ui.healthcheck.bridge"] = healthcheck_stub(c),
		["diagnostics.ui.healthcheck.report"] = {
			redaction_context = function() return { home = "/home/jdoe", user = "jdoe", case_insensitive = false } end,
			perform = function(action, _, _, _, _, _, owner)
				c.performed[#c.performed + 1] = action
				c.owner = owner
				if c.perform then return c.perform(action, owner) end
				return { cancel = function() c.cancels = c.cancels + 1 end }
			end,
		},
		["core.fs.adapters.storage"] = { get = function(key, default) if key == SETTING then return c.stored end return default end },
		["settings.engine.scope.script_scope"] = {
			retry_edit = function(key) c.edits[#c.edits + 1] = { "retry", key }; return c.retry ~= false end,
			edit_setting = function(key, value) c.edits[#c.edits + 1] = { "edit", key, value }; return c.edit ~= false end,
		},
		["menu.engine.manifest_reader"] = { default_for = function(path) if path == SETTING then return c.default end end },
		["core.i18n.engine.i18n"] = { get = function(key) return key end, get_locale = function() return "de" end },
		["platform.focus.application_notifier"] = { send = function(message, opts) c.notified[#c.notified + 1] = { message, opts } end },
	}
end

--- Runs body(bridge, c) over the real bridge and recording collaborators.
--- @param body function
local function with_bridge(body)
	local c = new_context()
	local stubs = collaborators(c)
	local saved = {}
	for name, stub in pairs(stubs) do saved[name], package.loaded[name] = package.loaded[name], stub end
	local logger = require("core.logger.engine.shim")
	local real = {}
	for _, level in ipairs({ "start", "success", "info", "warn", "error", "debug" }) do
		real[level] = logger[level]
		logger[level] = function(tag, message, ...)
			if tag == "bridge.error_dialog" then c.logs[#c.logs + 1] = level .. ": " .. string.format(message, ...) end
		end
	end
	local ok, err = xpcall(function()
		local bridge = helpers.load_module(BRIDGE)
		bridge.defer = function(fn, delay) c.deferred[#c.deferred + 1] = { fn = fn, delay = delay }; return true end
		bridge.clock = function() return c.now end
		body(bridge, c)
	end, debug.traceback)
	for level, fn in pairs(real) do logger[level] = fn end
	for name in pairs(stubs) do package.loaded[name] = saved[name] end
	package.loaded[BRIDGE] = nil
	if not ok then error(err, 0) end
end

--- Runs the queued callbacks once.
--- @param c table
local function run(c)
	local queued = c.deferred
	c.deferred = {}
	for _, item in ipairs(queued) do item.fn() end
end

--- The routed context of the current page.
--- @param c table
--- @return table
local function page(c) return { app_name = "error_dialog", epoch = c.epoch, close_owned_window = function() return true end } end

--- Opens a window for one error and lets the page ask for it.
--- @return table message
local function open(bridge, c, name)
	bridge.on_error(name or "first", (name or "first") .. " failed", "it failed")
	run(c)
	return bridge.on_message("ready", {}, page(c))
end

--- Whether one log line holds the text.
--- @return boolean
local function logged(c, text)
	for _, line in ipairs(c.logs) do if line:find(text, 1, true) then return true end end
	return false
end

--- A transaction token.
local function token(key) return { pending = function() return false end, edit_key = key } end

return {
	SETTING = SETTING, shared_document = shared_document, with_bridge = with_bridge,
	run = run, page = page, open = open, logged = logged, token = token,
}
