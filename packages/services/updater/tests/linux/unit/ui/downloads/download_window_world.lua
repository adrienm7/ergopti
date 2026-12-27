--- tests/unit/updater/ui/downloads/download_window_world.lua

--- ==============================================================================
--- MODULE: Download Window World
--- DESCRIPTION:
--- The real Linux download bridge over one controlled webview host: documents
--- are opaque owners the test marks current or retired, every page call and
--- host call is recorded, and the log lines are kept with their level.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local NAMES = { "core.ui.ui.webview_manager", "updater.ui.download_window.bridge",
	"updater.ui.download_window.install_progress", "core.logger.engine.shim", "core.i18n.engine.i18n",
	"core.logger.engine.monotonic", "core.timing.engine.timings" }

local function logger(world)
	local stub = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		stub[level] = function(tag, format, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	return stub
end

local function record(world, ...) world.calls[#world.calls + 1] = table.concat({ ... }, " ") end

local function host_of(world)
	local host = {}
	function host.show(app)
		record(world, "show", app)
		if world.on_show then return world.on_show() end
		return true
	end
	function host.hide(app, epoch)
		record(world, "hide", app, tostring(epoch))
		if world.on_hide then return world.on_hide() end
		return true
	end
	function host.current_epoch(app) record(world, "epoch", app); return world.epoch end
	function host.is_visible(app)
		record(world, "visible", app)
		if world.on_visible then return world.on_visible() end
		return world.visible
	end
	function host.bring_to_front(app)
		record(world, "front", app)
		if world.on_front then return world.on_front() end
		return true
	end
	function host.document_owner_current(owner)
		if world.on_current then return world.on_current(owner) end
		return owner.current
	end
	function host.document_owner_retained(owner)
		if world.on_retained then return world.on_retained(owner) end
		return owner.retained
	end
	function host.eval_owned_js(app, owner, code)
		world.codes[#world.codes + 1] = code
		world.evals[#world.evals + 1] = { app = app, owner = owner, code = code }
		if world.on_eval then return world.on_eval(code) end
		return true
	end
	return host
end

local function pause_state(world)
	local state = {}
	state.is_paused = function()
		if world.on_paused then return world.on_paused(state) end
		return world.paused
	end
	return state
end

--- Adds the page-side acts a test performs.
local function add_page(world)
	--- A fresh native document.
	function world.document() return { current = true, retained = true } end
	--- The page of the given (or a fresh) document reports itself ready.
	function world.ready(owner, state)
		owner, state = owner or world.owner, state or world.state
		return world.bridge.on_message("ready", state, { document_owner = owner })
	end
	--- The page sends one message.
	function world.send(payload, owner, state)
		return world.bridge.on_message(payload, state or world.state,
			{ document_owner = owner or world.owner })
	end
	--- Opens one session; extra fields override the defaults.
	function world.open(extra)
		local opts = { kind = "ollama_model", label = "Model" }
		for key, value in pairs(extra or {}) do opts[key] = value end
		return world.bridge.show(opts)
	end
	function world.last() return world.codes[#world.codes] or "" end
	function world.logged(level, needle)
		for _, line in ipairs(world.logs) do
			if line.level == level and line.text:find(needle, 1, true) then return line end
		end
		return nil
	end
	function world.called(text)
		local count = 0
		for _, call in ipairs(world.calls) do if call == text then count = count + 1 end end
		return count
	end
end

--- Runs a body against a fresh bridge and restores every replaced module.
--- @param body function(world)
function M.with(body)
	local restore = helpers.keep_loaded(NAMES)
	local world = { calls = {}, codes = {}, evals = {}, logs = {}, epoch = 41, paused = false,
		visible = false, texts = {} }
	local ok, err = xpcall(function()
		package.loaded["core.logger.engine.shim"] = logger(world)
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return world.texts[key] or key end }
		world.host = host_of(world)
		package.loaded["core.ui.ui.webview_manager"] = world.host
		package.loaded["updater.ui.download_window.bridge"] = nil
		world.bridge = require("updater.ui.download_window.bridge")
		add_page(world)
		world.owner, world.state = world.document(), pause_state(world)
		world.new_state = function() return pause_state(world) end
		body(world)
	end, debug.traceback)
	restore()
	if not ok then error(err, 0) end
end

--- A verified TLS refusal, as the transport reports it.
function M.certificate()
	return { backend = "curl", stage = "tls", curl_exit = 60,
		failure_provenance = "verified", tls_verification = "enforced" }
end

return M
