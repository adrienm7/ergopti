--- tests/unit/updater/ui/update_check/update_check_world.lua

--- ==============================================================================
--- MODULE: Update Check Window World
--- DESCRIPTION:
--- The real Linux update-check bridge and the real shared check session over
--- controlled ports: the webview manager, the download window, the updater, the
--- menu hooks, the clock and the shell. Every effect and log line is recorded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

local NAMES = { "core.ui.ui.webview_manager", "updater.ui.download_window.bridge", "diagnostics.ui.error_dialog",
	"updater.ui.changelog.bridge", "core.process.adapters.shell_runner", "core.fs.engine.regular_file_reader",
	"core.logger.engine.sink", "core.logger.engine.monotonic", "core.timing.engine.timings",
	"core.process.engine.system_commands", "core.logger.engine.shim", "core.i18n.engine.i18n",
	"updater.ui.update_check" }

local function logger(world)
	local stub = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "done" }) do
		stub[level] = function(tag, format, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	return stub
end

local function add(list, value) list[#list + 1] = value end

local function window_ports(world)
	package.loaded["core.ui.ui.webview_manager"] = {
		show = function(app)
			add(world.shown, app)
			if world.on_show then return world.on_show(app) end
			return true
		end,
		hide = function(app)
			add(world.hidden, app)
			if world.on_hide then return world.on_hide() end
			return true
		end,
		eval_js = function(app, js)
			local payload = js:match("^if%(window%.receiveUpdateCheck%)window%.receiveUpdateCheck%((.*)%)$")
			add(world.pushed, { app = app, js = js, message = payload and Json.decode(payload) })
			if world.on_push then return world.on_push() end
			return true
		end,
	}
	package.loaded["updater.ui.download_window.bridge"] = {
		show = function(opts)
			world.window = opts
			add(world.windows, opts)
			if world.window_refused then return nil end
			return 7
		end,
		update = function(id, percent, detail, line, transfer)
			add(world.frames, { id = id, percent = percent, detail = detail, line = line, transfer = transfer })
		end,
		complete = function(id, ok, message, receipt)
			add(world.completed, { id = id, ok = ok, message = message, receipt = receipt })
		end,
		retire = function(id) add(world.retired, id) end,
	}
end

local function other_ports(world)
	package.loaded["diagnostics.ui.error_dialog"] = {
		report = function(record, complete, current)
			add(world.reports, { record = record, current = current })
			complete(true)
		end,
	}
	package.loaded["updater.ui.changelog.bridge"] = {
		push_subscribed_channel = function(id) add(world.channel_pushes, id) end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		has_command = function(name)
			if name ~= "xdg-open" then return false end
			return world.xdg
		end,
		quote = function(text) return "'" .. text .. "'" end,
		run = function(command)
			add(world.commands, command)
			return world.run_answer
		end,
	}
	package.loaded["core.process.engine.system_commands"] = { path = function(name) return "/bin/" .. name end }
	package.loaded["core.fs.engine.regular_file_reader"] = { open = function(path)
		add(world.opened_files, path)
		if world.on_open_file then return world.on_open_file() end
		return { close = function() return true end }
	end }
	package.loaded["core.logger.engine.sink"] = { main_log_path = function() return "/tmp/today.log" end }
	package.loaded["core.logger.engine.monotonic"] = { now_ms = function() return world.now end }
	package.loaded["core.timing.engine.timings"] = { ms = function(section, key)
		add(world.timing_asked, section .. "." .. key)
		return 250
	end }
end

--- The updater the menu hands to the bridge.
local function updater_of(world)
	local up = {}
	function up.get_channel() return world.channel end
	function up.current_version() return "1.0.0" end
	function up.repo_info() return { owner = "owner", repo = "repo" } end
	function up.get_state() return world.state end
	function up.get_cached_release() return world.release end
	function up.set_channel(id)
		add(world.sets, id)
		if world.on_set then return world.on_set() end
		world.channel = id
		return true
	end
	function up.check_for_updates(channel, callback)
		add(world.checks, { channel = channel, callback = callback })
		if world.on_check then return world.on_check(channel, callback) end
		return true
	end
	function up.download_update(url, done, progress)
		add(world.downloads, { url = url, done = done, progress = progress })
		if world.on_download then return world.on_download(done, progress) end
		return true
	end
	function up.download_release(release, done, reserved, progress)
		add(world.redownloads, { release = release, done = done, reserved = reserved, progress = progress })
		if world.on_redownload then return world.on_redownload(done, progress) end
		return true
	end
	function up.install_update(path)
		add(world.installs, path)
		if world.on_install then return world.on_install(path) end
		return true
	end
	function up.cancel_update()
		world.cancels = world.cancels + 1
		if world.on_cancel_update then return world.on_cancel_update() end
		return true
	end
	return up
end

local function add_acts(world)
	--- The answer of the check at index (the last one by default).
	function world.answer(result, index)
		world.checks[index or #world.checks].callback(false, nil, nil, result)
	end
	function world.message() return world.pushed[#world.pushed].message end
	function world.logged(level, text)
		for _, line in ipairs(world.logs) do
			if line.level == level and line.text == text then return line end
		end
		return nil
	end
	function world.offer()
		return world.bridge.download_offered(world.updater, world.release, world.ctx)
	end
	--- Settles the download at index (the last one by default).
	function world.deliver(...) world.downloads[#world.downloads].done(...) end
end

local function fresh_world()
	local world = { channel = "dev", state = "idle", xdg = true, run_answer = true, now = 1000, cancels = 0 }
	for _, list in ipairs({ "shown", "hidden", "pushed", "windows", "frames", "completed", "retired", "reports",
		"channel_pushes", "commands", "opened_files", "timing_asked", "sets", "checks", "downloads",
		"redownloads", "installs", "logs", "finished", "menu" }) do
		world[list] = {}
	end
	world.release = { tag = "v2.0.0", download_url = "https://x.invalid/a", checksum_url = "https://x.invalid/s",
		size = 1000 }
	world.updater = updater_of(world)
	world.ctx = {
		updater = world.updater,
		on_menu_changed = function() add(world.menu, true) end,
		on_update_finished = function(...)
			add(world.finished, { ... })
			if world.on_finished then return world.on_finished() end
			return true
		end,
		on_open_today_log = function() return true end,
	}
	add_acts(world)
	return world
end

--- Runs a body against a fresh bridge and restores every replaced module.
--- @param body function(world)
function M.with(body)
	local restore = helpers.keep_loaded(NAMES)
	local Installation = require("core.lifecycle.engine.installation")
	local is_source_run = Installation.is_source_run
	local world = fresh_world()
	local ok, err = xpcall(function()
		Installation.is_source_run = function() return world.source_run == true end
		package.loaded["core.logger.engine.shim"] = logger(world)
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key .. " {1} {tag}" end }
		window_ports(world)
		other_ports(world)
		package.loaded["updater.ui.update_check"] = nil
		world.bridge = require("updater.ui.update_check")
		body(world)
	end, debug.traceback)
	Installation.is_source_run = is_source_run
	restore()
	if not ok then error(err, 0) end
end

--- An answer offering the cached release, with one newer channel.
function M.available()
	return { state = "available", channel = "dev", current = "1.0.0", latest = "v2.0.0",
		others = { { channel = "main", tag = "v3.0.0" } } }
end

return M
