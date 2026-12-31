--- tests/unit/menu/ui/transactions/test_uninstall_protocol_mut.lua

--- ==============================================================================
--- MODULE: Application Uninstall Protocol
--- DESCRIPTION:
--- Pins every dialog, log line, worker argument and native phase of the
--- uninstall action over inert doubles. No worker starts and nothing is removed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local TAG = "menu.ui.transactions.uninstall"
local APP_DIRS = {
	macos = { support_relative = "Library/Application Support/App" },
	owned_runtime = { macos_folder_name = "Runtime" },
}
local CONFIRM = "alert|T:menu.global.uninstall|dialog.uninstall.confirm_with_locations"
	.. "(/Users/t/conf;/Users/t/logs;/Users/t/Library/Application Support/App\n/Users/t/cache;"
	.. "T:dialog.uninstall.credentials_keychain)|T:button.remove|T:button.cancel|warning"
local CHOOSE = "choose|T:menu.global.uninstall|T:dialog.uninstall.erase_question|T:dialog.uninstall.keep_data"
	.. ",T:dialog.uninstall.erase_all|T:button.cancel|T:dialog.uninstall.keep_data"
local FAILED = "alert|T:menu.global.uninstall|T:dialog.uninstall.failed|T:button.ok|nil|critical"

--- Calls back with the folder names of a made-up application.
local function with_app_dirs(callback)
	return helpers.with_fresh_modules({ "core.fs._generated.app_dirs" }, function()
		package.loaded["core.fs._generated.app_dirs"] = APP_DIRS
		return callback()
	end)
end

--- Builds one action and its doubles; `world` fields script the replies.
local function build(world)
	world = world or {}
	world.module = World.load("menu.ui.transactions.uninstall")
	world.logger, world.logs = World.recording_logger()
	world.journal = {}
	local function log(...)
		local parts = table.pack(...)
		for index = 1, parts.n do parts[index] = tostring(parts[index]) end
		world.journal[#world.journal + 1] = table.concat(parts, "|")
	end
	world.pending = world.pending or {}
	world.deps = {
		logger = world.logger,
		updater = { is_local_source = function() return world.source == true end },
		lifecycle = {
			is_pending = function() return table.remove(world.pending, 1) == true end,
			request_user_exit = function(reason)
				log("exit", reason)
				if world.exit == nil then return true end
				return world.exit.value
			end,
		},
		i18n = {
			get = function(key) return "T:" .. key end,
			format = function(key, ...) return key .. "(" .. table.concat({ ... }, ";") .. ")" end,
		},
		dialog = {
			block_alert = function(title, text, first, second, style)
				log("alert", title, text, first, second, style)
				if style == "critical" then return nil end
				return world.answer or "T:button.remove"
			end,
			choose = function(title, text, choices, cancel, default)
				log("choose", title, text, table.concat(choices, ","), cancel, default)
				if world.choice == "raise" then error("no dialog", 0) end
				if world.choice == nil then return 1 end
				return world.choice
			end,
		},
		resolver = { resolve = function()
			if world.unresolved then return nil, "source tree" end
			return "/Applications/App.app/worker", nil, { identity = "exact" }
		end },
		paths = {
			get_config_dir = function() return world.config or "/Users/t/conf/" end,
			get_logs_dir = function() return "/Users/t/logs//" end,
			cache_dir = function() return "/Users/t/cache" end,
		},
		getenv = function(name) log("getenv", name); return world.home or "/Users/t/" end,
		shell = { spawn = function(executable, arguments, done, chunk, environment)
			log("spawn", executable, table.concat(arguments, ","), environment.identity)
			world.done, world.chunk = done, chunk
			return {
				start = function() log("start"); return world.start ~= false end,
				terminate = function() log("terminate"); return true end,
				set_input = function(text) log("input", text); return world.input ~= false end,
			}
		end },
	}
	function world.run() return with_app_dirs(function() return world.module.run(world.deps) end) end
	return world
end

--- Builds an action whose worker started, with an empty journal.
local function started(world)
	world = build(world)
	helpers.assert_eq(world.run(), true)
	World.take(world.journal)
	World.take(world.logs)
	return world
end

--- Resolves the data locations for the given folders.
local function locations(config, logs, cache, home)
	return with_app_dirs(function()
		return World.load("menu.ui.transactions.uninstall").data_locations({
			get_config_dir = function() return config end,
			get_logs_dir = function() return logs end,
			cache_dir = function() return cache end,
		}, home)
	end)
end

helpers.describe("uninstall data locations", function()
	helpers.it("requires an absolute home folder and blames its caller", function()
		local module = World.load("menu.ui.transactions.uninstall")
		for _, home in ipairs({ false, "", "Users/t", 12 }) do
			local ok, message = pcall(function() module.data_locations({}, home) end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(message:match("([^/]+):%d+: "), "test_uninstall_protocol_mut.lua")
			helpers.assert_eq((message:gsub("^[^\n]-%.lua:%d+: ", "")),
				"uninstall.data_locations: an absolute HOME is required")
		end
	end)

	helpers.it("names each folder without its trailing slashes, in a fixed order", function()
		helpers.assert_eq(locations("/c//", "/l/", "/k/", "/Users/t//"), {
			config = "/c",
			logs = "/l",
			internal = { "/Users/t/Library/Application Support/App", "/k" },
			folders = { "/c", "/l", "/Users/t/Library/Application Support/App", "/k",
				"/Users/t/Library/Application Support/Runtime" },
		})
	end)

	helpers.it("drops a folder inside another one and names equal folders once", function()
		helpers.assert_eq(locations("/data/conf", "/data", "/data", "/Users/t").folders, {
			"/data", "/Users/t/Library/Application Support/App", "/Users/t/Library/Application Support/Runtime" })
		helpers.assert_eq(locations("/data", "/data/logs", "/data/logs/cache", "/Users/t").folders, {
			"/data", "/Users/t/Library/Application Support/App", "/Users/t/Library/Application Support/Runtime" })
	end)

	helpers.it("keeps a sibling whose name only starts alike", function()
		helpers.assert_eq(locations("/data", "/data-logs", "/dat", "/Users/t").folders, { "/data", "/data-logs",
			"/Users/t/Library/Application Support/App", "/dat", "/Users/t/Library/Application Support/Runtime" })
	end)
end)

helpers.describe("uninstall confirmation", function()
	helpers.it("names the data, asks for its fate, then starts the worker", function()
		local world = build()
		helpers.assert_eq(world.run(), true)
		helpers.assert_eq(world.journal, { "getenv|HOME", CONFIRM, CHOOSE,
			"spawn|/Applications/App.app/worker|--uninstall,T:menu.global.uninstall,T:dialog.uninstall.failed|exact",
			"start" })
		helpers.assert_eq(world.logs, { "info|" .. TAG .. "|Uninstall confirmed; personal data kept." })
		World.take(world.journal)
		helpers.assert_eq(world.run(), false, "a running uninstall admits no second one")
		helpers.assert_eq(world.journal, {})
	end)

	helpers.it("hands every folder to the worker when erasing", function()
		local world = build({ choice = 2 })
		helpers.assert_eq(world.run(), true)
		helpers.assert_eq(world.journal[4], "spawn|/Applications/App.app/worker|--uninstall-erase-all,"
			.. "T:menu.global.uninstall,T:dialog.uninstall.failed,T:dialog.uninstall.erase_incomplete,"
			.. "/Users/t/conf,/Users/t/logs,/Users/t/Library/Application Support/App,/Users/t/cache,"
			.. "/Users/t/Library/Application Support/Runtime|exact")
		helpers.assert_eq(world.logs, { "info|" .. TAG .. "|Uninstall confirmed; personal data will be erased." })
	end)

	helpers.it("only logs a click on a version run from source", function()
		local world = build({ source = true })
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq(world.journal, {})
		helpers.assert_eq(world.logs, { "info|" .. TAG
			.. "|Uninstall ignored: this is a local version run from source, with nothing to remove." })
	end)

	helpers.it("does nothing while a reload or quit is pending", function()
		local world = build({ pending = { true } })
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq({ world.journal, world.logs }, { {}, {} })
	end)
end)

helpers.describe("uninstall refusals", function()
	helpers.it("stops silently when either dialog is dismissed, then can start again", function()
		local world = build({ answer = "T:button.cancel" })
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq(world.journal, { "getenv|HOME", CONFIRM })
		world.answer, world.choice = nil, 3
		World.take(world.journal)
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq(world.journal, { "getenv|HOME", CONFIRM, CHOOSE })
		helpers.assert_eq(world.logs, {})
		world.choice = 1
		helpers.assert_eq(world.run(), true)
	end)

	helpers.it("reports an unresolved worker, home or data dialog and releases the action", function()
		local world = build({ unresolved = true })
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq(world.journal, { FAILED })
		helpers.assert_eq(world.logs, { "error|" .. TAG .. "|Uninstall refused: source tree." })
		world.unresolved, world.home = nil, "relative"
		World.take(world.journal)
		World.take(world.logs)
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq(world.journal, { "getenv|HOME", FAILED })
		helpers.assert_eq(#world.logs, 1)
		helpers.assert_contains(world.logs[1], "uninstall.data_locations: an absolute HOME is required.")
		world.home, world.choice = nil, "raise"
		World.take(world.journal)
		World.take(world.logs)
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq(world.journal, { "getenv|HOME", CONFIRM, CHOOSE, FAILED })
		helpers.assert_eq(world.logs, { "error|" .. TAG .. "|Uninstall refused: no dialog." })
		world.choice = nil
		helpers.assert_eq(world.run(), true)
	end)

	helpers.it("refuses a quit that began while the dialogs were open", function()
		local world = build({ pending = { false, true } })
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq(world.journal, { "getenv|HOME", CONFIRM, CHOOSE, FAILED })
		helpers.assert_eq(world.logs, {
			"error|" .. TAG .. "|Uninstall refused: another terminal transaction is pending." })
	end)

	helpers.it("terminates a worker that could not start", function()
		local world = build({ start = false })
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq({ world.journal[5], world.journal[6], world.journal[7], world.journal[8] },
			{ "start", "terminate", FAILED })
		helpers.assert_eq(world.logs[2], "error|" .. TAG .. "|Uninstall refused: native worker could not start.")
		world.start = true
		helpers.assert_eq(world.run(), true)
	end)
end)

helpers.describe("uninstall default ports", function()
	helpers.it("falls back to the driver's own modules for every absent port", function()
		local world = build({ unresolved = true })
		local modules = {
			["core.logger.engine.logger"] = "logger",
			["updater.engine"] = "updater",
			["core.lifecycle.engine.shutdown.termination_coordinator"] = "lifecycle",
			["core.i18n.engine.i18n"] = "i18n",
			["core.ui.engine.dialog_util"] = "dialog",
			["keyboard.adapters.karabiner.lease_helper"] = "resolver",
			["core.process.adapters.shell_runner"] = "shell",
			["settings.engine.paths"] = "paths",
		}
		local names = {}
		for name in pairs(modules) do names[#names + 1] = name end
		local original = os.getenv
		local ok, message = pcall(helpers.with_fresh_modules, names, function()
			for name, port in pairs(modules) do package.loaded[name] = world.deps[port] end
			os.getenv = world.deps.getenv
			helpers.assert_eq(with_app_dirs(function() return world.module.run() end), false)
			helpers.assert_eq(world.logs, { "error|" .. TAG .. "|Uninstall refused: source tree." })
			world.unresolved = nil
			World.take(world.journal)
			helpers.assert_eq(with_app_dirs(function() return world.module.run() end), true)
			helpers.assert_eq(world.journal[1], "getenv|HOME")
			helpers.assert_eq(world.journal[5], "start")
		end)
		os.getenv = original
		assert(ok, message)
	end)
end)

helpers.describe("uninstall native protocol", function()
	helpers.it("commits on READY and quits on ACK, whatever the chunks", function()
		local world = started()
		helpers.assert_eq(world.chunk(nil, nil), true, "an empty read is no message")
		helpers.assert_eq(world.chunk(nil, "REA"), true)
		helpers.assert_eq(world.journal, {})
		helpers.assert_eq(world.chunk(nil, "DY\nAC"), true)
		helpers.assert_eq(world.journal, { "input|COMMIT\n" })
		helpers.assert_eq(world.chunk(nil, "K\n"), true)
		helpers.assert_eq(world.journal, { "input|COMMIT\n", "exit|menu_uninstall" })
		helpers.assert_eq(world.logs, {
			"info|" .. TAG .. "|Confirmed uninstall handed to the native exit observer." })
		helpers.assert_eq(world.run(), false, "the action stays owned until the driver exits")
	end)

	helpers.it("handles READY and ACK of one chunk in order", function()
		local world = started()
		helpers.assert_eq(world.chunk(nil, "READY\nACK\n"), true)
		helpers.assert_eq(world.journal, { "input|COMMIT\n", "exit|menu_uninstall" })
	end)

	helpers.it("refuses an unknown, early or repeated message", function()
		for _, text in ipairs({ "ACK\n", "HELLO\n", "\n", "ready\n" }) do
			local world = started()
			helpers.assert_eq(world.chunk(nil, text), false, text)
			helpers.assert_eq(world.journal, { "terminate", FAILED })
			helpers.assert_eq(world.logs, {
				"error|" .. TAG .. "|Uninstall refused: unexpected native protocol state." })
		end
		local world = started()
		helpers.assert_eq(world.chunk(nil, "READY\nREADY\n"), false)
		helpers.assert_eq(world.journal, { "input|COMMIT\n", "terminate", FAILED })
		world = started()
		helpers.assert_eq(world.chunk(nil, "READY\nACK\nACK\n"), false, "one acknowledgement quits once")
		helpers.assert_eq(world.journal, { "input|COMMIT\n", "exit|menu_uninstall", "terminate", FAILED })
	end)

	helpers.it("reports one failure when a worker exits inside its own refused start", function()
		local world = build()
		local spawn = world.deps.shell.spawn
		world.deps.shell.spawn = function(...)
			local task = spawn(...)
			task.start = function() world.done(71); return false end
			return task
		end
		helpers.assert_eq(world.run(), false)
		helpers.assert_eq({ world.journal[5], world.journal[6], world.journal[7] }, { "terminate", FAILED })
		helpers.assert_eq(world.logs[2], "error|" .. TAG .. "|Uninstall refused: native worker exited with status 71.")
		helpers.assert_eq(world.logs[3], nil)
	end)
end)

helpers.describe("uninstall native failures", function()
	helpers.it("accepts 128 buffered bytes and refuses one more", function()
		local world = started()
		helpers.assert_eq(world.chunk(nil, ("x"):rep(128)), true)
		helpers.assert_eq(world.journal, {})
		helpers.assert_eq(world.chunk(nil, "x"), false)
		helpers.assert_eq(world.journal, { "terminate", FAILED })
		helpers.assert_eq(world.logs, { "error|" .. TAG .. "|Uninstall refused: invalid native protocol." })
	end)

	helpers.it("refuses a failed authorization write and a refused exit", function()
		local world = started({ input = false })
		helpers.assert_eq(world.chunk(nil, "READY\n"), false)
		helpers.assert_eq(world.journal, { "input|COMMIT\n", "terminate", FAILED })
		helpers.assert_eq(world.logs, { "error|" .. TAG .. "|Uninstall refused: native authorization write failed." })
		world = started({ exit = { value = 1 } })
		helpers.assert_eq(world.chunk(nil, "READY\nACK\n"), false)
		helpers.assert_eq(world.journal, { "input|COMMIT\n", "exit|menu_uninstall", "terminate", FAILED })
		helpers.assert_eq(world.logs[2], "error|" .. TAG .. "|Uninstall refused: controlled exit was refused.")
	end)

	helpers.it("reports a worker that ended without a status", function()
		local world = started()
		world.done(nil)
		helpers.assert_eq(world.logs, { "error|" .. TAG .. "|Uninstall refused: native worker exited with status nil." })
	end)

	helpers.it("reports the worker's exit once and ignores its late output", function()
		local world = started()
		world.done(70)
		helpers.assert_eq(world.journal, { "terminate", FAILED })
		helpers.assert_eq(world.logs, { "error|" .. TAG .. "|Uninstall refused: native worker exited with status 70." })
		world.done(70)
		helpers.assert_eq(world.chunk(nil, "READY\n"), false)
		helpers.assert_eq(world.journal, { "terminate", FAILED })
		local done, chunk = world.done, world.chunk
		helpers.assert_eq(world.run(), true, "the failure releases the action")
		World.take(world.journal)
		done(70)
		helpers.assert_eq(chunk(nil, "READY\n"), false)
		helpers.assert_eq(world.journal, {}, "an old worker cannot fail the new one")
		helpers.assert_eq(world.chunk(nil, "READY\n"), true)
	end)
end)

return true
