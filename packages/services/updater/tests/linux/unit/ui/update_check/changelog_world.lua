--- tests/unit/updater/ui/update_check/changelog_world.lua

--- ==============================================================================
--- MODULE: Versions Window World
--- DESCRIPTION:
--- The real Linux release-notes bridge over controlled ports: the webview
--- manager, the updater manager, the shell, the clock and the shared install
--- session, whose ports are captured so each can be driven on its own.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local NAMES = { "core.ui.ui.webview_manager", "updater.engine.manager", "updater.engine.release_install",
	"core.process.adapters.shell_runner", "core.process.engine.system_commands", "core.logger.engine.shim",
	"core.logger.engine.monotonic", "core.timing.engine.timings", "core.network.adapters.http_client",
	"updater.ui.changelog.bridge" }

local function add(list, value) list[#list + 1] = value end

local function logger(world)
	local stub = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "done" }) do
		stub[level] = function(tag, format, ...)
			add(world.logs, { level = level, tag = tag, text = string.format(format, ...) })
			-- A log sink can reenter its caller: a test changes the page there.
			if world.on_log then world.on_log(string.format(format, ...)) end
		end
	end
	return stub
end

local function host_of(world)
	local host = {}
	function host.document_owner_current(document) return document.current end
	function host.document_owner_retained(document) return document.retained end
	function host.current_epoch() return world.epoch end
	function host.is_visible() return world.visible end
	function host.get_daemon_state() return world.daemon end
	function host.eval_js(app, script)
		add(world.scripts, { app = app, script = script })
		return world.eval_answer
	end
	function host.eval_owned_js(app, document, script)
		add(world.scripts, { app = app, script = script, document = document })
		return world.eval_answer
	end
	return host
end

--- The updater manager, the owner of the channel and of the release records.
local function manager_of(world)
	local Channels = require("updater.engine.manager").CHANNELS
	local manager = { CHANNELS = Channels }
	function manager.get_channel() return world.channel end
	function manager.set_channel(id)
		add(world.sets, id)
		if world.on_set then return world.on_set(id) end
		world.channel = id
		return true
	end
	function manager.get_cached_release() return world.cached end
	function manager.webkit_version() return "2.44" end
	function manager.system_refusal(chunk) return world.refused and chunk:find(world.refused, 1, true) end
	function manager.repo_info() return { owner = "owner", repo = "repo" } end
	function manager.current_version() return "0.0.1" end
	function manager.installed_channel() return world.channel end
	function manager.feed_install_available() return world.feed_install end
	return manager
end

local function session_of(world)
	local session = {}
	function session.install(tag, channel) add(world.installed, { tag = tag, channel = channel }) end
	function session.busy() return world.busy end
	function session.pending() return world.pending end
	function session.retire() world.retired = world.retired + 1 end
	function session.complete_restart() world.restarts = world.restarts + 1; return world.restart_answer end
	function session.failure_action(...) add(world.actions, { ... }) end
	return session
end

local function stub_ports(world, Real)
	package.loaded["updater.engine.release_install"] = {
		REASON = Real.REASON,
		download_reason = Real.download_reason,
		restorable_backup = Real.restorable_backup,
		new = function(ports)
			add(world.created, ports)
			world.ports = ports
			return session_of(world)
		end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		has_command = function(name) return name == "xdg-open" and world.xdg end,
		quote = function(text) return "'" .. text .. "'" end,
		run = function(command) add(world.commands, command); return world.run_answer end,
	}
	package.loaded["core.process.engine.system_commands"] = { path = function(name) return "/bin/" .. name end }
	package.loaded["core.logger.engine.monotonic"] = { now_ms = function() return world.now end }
	local timings = require("core.timing.engine.timings")
	package.loaded["core.timing.engine.timings"] = {
		count = timings.count,
		ms = function(section, key)
			add(world.timing_asked, section .. "." .. key)
			return 250
		end,
	}
end

local function add_acts(world)
	function world.context(overrides)
		local context = { app_name = "changelog", epoch = world.epoch, document_owner = world.document }
		for key, value in pairs(overrides or {}) do context[key] = value end
		return context
	end
	function world.send(payload, state, context)
		return world.bridge.on_message(payload, state or world.daemon, context or world.context())
	end
	--- Answers the request at index (the last one by default).
	function world.respond(status, body, err, index)
		world.requests[index or #world.requests].callback(status, body, err)
	end
	function world.last() return world.pushes[#world.pushes] end
	function world.logged(level, text)
		for _, line in ipairs(world.logs) do
			if line.level == level and line.text:find(text, 1, true) then return line end
		end
		return nil
	end
	function world.document_owner() return { current = true, retained = true } end
end

local function fresh_world()
	local world = { epoch = 3, visible = true, eval_answer = true, channel = "dev", xdg = true, run_answer = true,
		now = 1000, busy = false, retired = 0, restarts = 0, restart_answer = true, paused = false,
		daemon_restarts = {}, feed_install = true }
	for _, list in ipairs({ "logs", "scripts", "sets", "installed", "created", "actions", "commands",
		"timing_asked", "pushes", "requests", "config_changes" }) do
		world[list] = {}
	end
	add_acts(world)
	world.document = world.document_owner()
	world.daemon = {
		_version = "9.9.9",
		is_paused = function() return world.paused end,
		restart_after_update = function(tag) add(world.daemon_restarts, tag); return true end,
		restart = function(reason) add(world.daemon_restarts, reason); return true end,
		on_config_changed = function() add(world.config_changes, true) end,
	}
	return world
end

--- Runs a body against a fresh bridge and restores every replaced module.
--- @param body function(world)
function M.with(body)
	require("updater.engine.manager")
	local restore = helpers.keep_loaded(NAMES)
	local Installation = require("core.lifecycle.engine.installation")
	local is_source_run = Installation.is_source_run
	local Real = require("updater.engine.release_install")
	local world = fresh_world()
	local ok, err = xpcall(function()
		Installation.is_source_run = function() return world.source_run == true end
		package.loaded["updater.engine.manager"] = manager_of(world)
		world.manager = package.loaded["updater.engine.manager"]
		package.loaded["core.logger.engine.shim"] = logger(world)
		world.host = host_of(world)
		package.loaded["core.ui.ui.webview_manager"] = world.host
		stub_ports(world, Real)
		package.loaded["updater.ui.changelog.bridge"] = nil
		world.bridge = require("updater.ui.changelog.bridge")
		world.bridge._push = function(payload, document)
			add(world.pushes, { payload = payload, document = document })
			return world.eval_answer
		end
		world.bridge._http_get = function(url, headers, timeout_ms, callback)
			add(world.requests, { url = url, headers = headers, timeout_ms = timeout_ms, callback = callback })
		end
		world.bridge._config_backup = { owner = function() return world.backup, world.backup_error end }
		body(world)
	end, debug.traceback)
	Installation.is_source_run = is_source_run
	restore()
	if not ok then error(err, 0) end
end

--- A GitHub release list naming the given tags.
function M.list(...)
	local rows = {}
	for _, tag in ipairs({ ... }) do rows[#rows + 1] = '{"tag_name":"' .. tag .. '","prerelease":true}' end
	return "[" .. table.concat(rows, ",") .. "]"
end

--- The public Atom feed naming the given tags of owner/repo.
function M.feed(...)
	local entries = {}
	for _, tag in ipairs({ ... }) do
		entries[#entries + 1] = '<entry><link rel="alternate" href="https://github.com/owner/repo/releases/tag/'
			.. tag .. '"/><updated>2026-01-01T00:00:00Z</updated></entry>'
	end
	return '<?xml version="1.0"?><feed xmlns="a">' .. table.concat(entries) .. "</feed>"
end

return M
