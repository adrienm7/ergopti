--- tests/unit/clipboard/engine/test_history_owner.lua

--- ==============================================================================
--- MODULE: Clipboard History Owner Tests (Linux)
--- DESCRIPTION:
--- The history as the daemon runs it: started, watched, written and read again
--- over the real files, cipher and settings, in folders of the test. Nothing of a
--- copy is in clear on the disk, in a log line, or in the folder that backups and
--- exports take; turned off or forgotten, nothing is left, the key included.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")

local FRESH = { "clipboard.engine.history_owner", "clipboard.engine.recorder", "clipboard.adapters.history_files" }
local LIMIT_MS = 10000

local function read(path)
	return (require("core.fs.adapters.file_system").read_with_status(path))
end

local function write(path, text)
	assert(require("core.fs.engine.private_file").replace(path, text) == true)
end

local function files_of(folder)
	local found = {}
	if not uv.fs_stat(folder) then return found end
	require("core.fs.engine.native_directory").walk(folder, nil, function(path, kind)
		if kind == "file" then found[#found + 1] = path end
	end)
	return found
end

--- Keeps every line the driver logs. Returns what puts the logger back.
local function record_logs(world)
	local Logger, levels = require("core.logger.engine.shim"), {}
	for _, name in ipairs({ "debug", "info", "warn", "error", "start", "success", "trace", "done" }) do
		levels[name] = Logger[name]
		Logger[name] = function(_, text, ...)
			world.logs[#world.logs + 1] = select("#", ...) > 0 and text:format(...) or text
		end
	end
	return function() for name, fn in pairs(levels) do Logger[name] = fn end end
end

--- Answers for the session's lock. Returns what puts the programs back.
local function fake_lock(world)
	local ShellRunner = require("core.process.adapters.shell_runner")
	local has, run_async, exec = ShellRunner.has_command, ShellRunner.run_async, ShellRunner.exec
	ShellRunner.has_command = function(name) return name == "loginctl" or has(name) end
	ShellRunner.run_async = function(_, _, _, done)
		done({ ok = true, stdout = world.lock .. "\n" })
		return { cancel = function() end }
	end
	ShellRunner.exec = function() return world.lock .. "\n" end
	return function() ShellRunner.has_command, ShellRunner.run_async, ShellRunner.exec = has, run_async, exec end
end

--- Gives the driver folders of the test. Returns what removes them.
local function own_folders(world, config)
	local Paths = require("settings.engine.paths")
	local config_path, state_path = Paths.config, Paths.state
	local root = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-clipboard-XXXXXX"))
	assert(uv.fs_mkdir(root .. "/config", 448))
	assert(uv.fs_mkdir(root .. "/state", 448))
	write(root .. "/config/config.toml", config or "")
	Paths.config = function(rel) return root .. "/config/" .. rel end
	Paths.state = function(rel) return root .. "/state/" .. rel end
	world.root = root
	return function()
		Paths.config, Paths.state = config_path, state_path
		os.execute("rm -rf '" .. root .. "'")
	end
end

--- The desktop: its clipboard, its fields, its clock and the history's window.
local function desktop_of(world)
	return {
		["core.events.timer_scheduler"] = {
			after = function(seconds, fn)
				local timer = { at = seconds, fn = fn }
				world.timers[timer] = true
				return timer
			end,
			cancel = function(timer) world.timers[timer] = nil end,
		},
		["platform.focus.secure_field_detector"] = { getVerdict = function() return world.verdict end },
		["clipboard.adapters.selection_watch"] = {
			WAYLAND = "wl-paste", X11 = "xclip",
			start = function(listener)
				world.watching, world.listener, world.starts = true, listener, world.starts + 1
				listener.on_begin("wl-paste")
			end,
			stop = function() world.watching = false end,
		},
		["clipboard.adapters.selection_reader"] = { PICTURE = "image/png", new = function()
			return {
				offers = function(done)
					local content = world.held
					done(content and { concealed = content.concealed == true, text = content.text ~= nil, picture = content.picture ~= nil })
				end,
				text = function(_, done) done(world.held.text) end,
				picture = function(_, done) done(world.held.picture) end,
				cancel = function() end,
			}
		end },
		["clipboard.ui.clipboard_history"] = { close = function() world.closed = world.closed + 1 end },
	}
end

--- What a test does with the world: time passes, the user copies, the daemon starts.
local function drive(world, Owner)
	--- Runs the timers due before some seconds, and the writes under way.
	function world.pass(seconds)
		uv.update_time()
		local deadline = uv.now() + LIMIT_MS
		local function due()
			for timer in pairs(world.timers) do
				if timer.at <= seconds then return timer end
			end
			return nil
		end
		repeat
			local timer = due()
			if timer then
				world.timers[timer] = nil
				timer.fn()
			end
			local pending = uv.run("nowait")
			uv.update_time()
			assert(uv.now() < deadline, "the history never settled")
			-- The last write under way may have just asked for a timer.
		until not timer and not pending and not due()
	end
	function world.copy(content)
		world.held = content
		world.listener.on_change()
		world.pass(0.5)
	end
	function world.start()
		Owner.start({ foreground = function() return world.app, world.title end,
			paused = function() return world.paused == true end, keys = world.keys,
			on_notice = function() world.redrawn = (world.redrawn or 0) + 1 end })
	end
	world.keys = {
		get = function(done)
			if world.key then done(world.key) else done(nil, world.key_reason or "absent") end
		end,
		set = function(key, done) world.key = key; done(true) end,
		forget = function(done) world.key = nil; done(true) end,
	}
end

--- Runs a body with a daemon's history over the test's own folders.
local function with_history(config, body)
	local OwnUse, Settings = require("clipboard.adapters.own_use"), require("clipboard.engine.clipboard_settings")
	local world = { lock = "no", held = nil, app = "org.example.Editor", title = "Notes", verdict = "insecure",
		logs = {}, watching = false, key = nil, closed = 0, timers = {}, starts = 0 }
	local saved = {}
	local undo = { own_folders(world, config), record_logs(world), fake_lock(world) }
	for _, name in ipairs(FRESH) do saved[name] = package.loaded[name] or false; package.loaded[name] = nil end
	for name, double in pairs(desktop_of(world)) do
		saved[name] = package.loaded[name] or false
		package.loaded[name] = double
	end
	OwnUse._reset_for_tests()
	Settings._reset_for_tests()
	local Owner = require("clipboard.engine.history_owner")
	drive(world, Owner)
	local ok, failure = xpcall(function() body(Owner, world) end, debug.traceback)
	pcall(Owner.stop)
	for name, module in pairs(saved) do package.loaded[name] = module or nil end
	for _, put_back in ipairs(undo) do put_back() end
	OwnUse._reset_for_tests()
	Settings._reset_for_tests()
	if not ok then error(failure, 0) end
end

local SECRET = "a sentence nobody else may read"

helpers.describe("clipboard history on Linux: custody", function()
	helpers.it("keeps the copies across a restart, encrypted, and shows none of them elsewhere", function()
		with_history(nil, function(Owner, world)
			world.start()
			world.copy({ text = SECRET })
			world.copy({ picture = "PNG " .. SECRET })
			Owner.stop()
			local found = files_of(world.root .. "/state")
			helpers.assert_eq(#found, 2, "the list and the picture")
			for _, path in ipairs(found) do
				helpers.assert_eq(uv.fs_stat(path).mode % 512, 384, path)
				local content = read(path)
				helpers.assert_nil(content:find(SECRET, 1, true), path)
				helpers.assert_nil(content:find("org.example", 1, true), path)
				helpers.assert_nil(content:find(world.key, 1, true), path)
			end
			helpers.assert_eq(files_of(world.root .. "/config"), { world.root .. "/config/config.toml" },
				"a backup and an export take this folder")
			local log = table.concat(world.logs, "\n")
			helpers.assert_true(#log > 0)
			for _, word in ipairs({ SECRET, "org.example", "Notes" }) do helpers.assert_nil(log:find(word, 1, true), word) end
			world.start()
			local clips = Owner.service().history.clips
			helpers.assert_eq(#clips, 2)
			helpers.assert_eq(clips[2].text, SECRET)
		end)
	end)

	helpers.it("records nothing while the driver is paused", function()
		with_history(nil, function(Owner, world)
			world.start()
			world.paused = true
			world.copy({ text = "while paused" })
			helpers.assert_eq(#Owner.service().history.clips, 0)
			world.paused = false
			world.copy({ text = "after" })
			helpers.assert_eq(Owner.service().history.clips[1].text, "after")
		end)
	end)

	helpers.it("lives in memory alone while the key store refuses", function()
		with_history(nil, function(Owner, world)
			world.key_reason = "locked"
			world.start()
			world.copy({ text = SECRET })
			helpers.assert_eq(#Owner.service().history.clips, 1)
			Owner.stop()
			helpers.assert_eq(#files_of(world.root .. "/state"), 0)
			helpers.assert_nil(world.key)
		end)
	end)

	helpers.it("does not bring back what it forgot when neither its file nor its key could be deleted", function()
		with_history(nil, function(Owner, world)
			world.start()
			world.copy({ text = SECRET })
			world.pass(5)
			local ports = Owner.service().ports
			local delete, forget = ports.delete, ports.keys.forget
			ports.delete = function() return false end
			ports.keys.forget = function(done) done(false) end
			Owner.service():forget()
			helpers.assert_eq(#Owner.service().history.clips, 0, "they do not come back")
			ports.delete, ports.keys.forget = delete, forget
			world.pass(5)
			Owner.stop()
			world.start()
			helpers.assert_eq(#Owner.service().history.clips, 0, "the next write took the place of the file")
		end)
	end)

	helpers.it("writes at the stop what a refused write left", function()
		with_history(nil, function(Owner, world)
			world.start()
			world.copy({ text = SECRET })
			world.pass(5)
			local ports = Owner.service().ports
			local write = ports.write
			ports.write = function() return false end
			helpers.assert_eq(Owner.service():save(), false)
			ports.write = write
			Owner.service():clear()
			Owner.service().ports.cancel(Owner.service().saving)
			Owner.service().saving = nil
			Owner.stop()
			world.start()
			helpers.assert_eq(#Owner.service().history.clips, 0, "the stop wrote what the refused write could not")
		end)
	end)

	helpers.it("leaves nothing of what was forgotten, its key included", function()
		with_history(nil, function(Owner, world)
			world.start()
			world.copy({ text = SECRET })
			world.copy({ picture = "PNG bytes" })
			world.pass(5)
			helpers.assert_eq(#files_of(world.root .. "/state"), 2)
			local key = world.key
			Owner.service():forget()
			world.pass(5)
			for _, path in ipairs(files_of(world.root .. "/state")) do
				helpers.assert_eq(read(path), "", "the history that starts again is empty: " .. path)
			end
			helpers.assert_true(world.key ~= key, "what a recovered file was encrypted with is gone")
			helpers.assert_eq(#Owner.service().history.clips, 0)
		end)
	end)
end)

helpers.describe("clipboard history on Linux: what is recorded", function()
	helpers.it("records no copy of a password manager, marked or not", function()
		with_history(nil, function(Owner, world)
			world.start()
			world.copy({ text = SECRET, concealed = true })
			world.app = "org.keepassxc.KeePassXC"
			world.copy({ text = SECRET .. "!" })
			helpers.assert_eq(#Owner.service().history.clips, 0)
		end)
	end)

	helpers.it("says that the desktop names no application, until it names one", function()
		with_history(nil, function(Owner, world)
			world.start()
			helpers.assert_eq(Owner.names_no_app(), false, "nothing was copied yet")
			world.app = nil
			world.copy({ text = "from an unnamed application" })
			helpers.assert_eq(#Owner.service().history.clips, 1)
			helpers.assert_eq(Owner.names_no_app(), true)
			helpers.assert_eq(world.redrawn, 1, "the menu is drawn again to say it")
			world.copy({ text = SECRET, concealed = true })
			helpers.assert_eq(#Owner.service().history.clips, 1, "what is marked is still left out")
			world.app = "org.example.Editor"
			world.copy({ text = "named" })
			world.app = nil
			world.copy({ text = "from an empty screen" })
			helpers.assert_eq(Owner.names_no_app(), false, "this desktop does name them")
			helpers.assert_eq(world.redrawn, 2, "once to say it, once to stop: never at each copy")
			world.listener.on_end("no watcher")
			helpers.assert_eq(Owner.refusal(), "no watcher")
			helpers.assert_eq(world.redrawn, 3, "a watch that ends is said too")
			Owner.stop()
			helpers.assert_eq(Owner.names_no_app(), false)
		end)
	end)

	helpers.it("records nothing behind the lock", function()
		with_history(nil, function(Owner, world)
			world.start()
			world.lock = "yes"
			world.copy({ text = SECRET })
			helpers.assert_eq(#Owner.service().history.clips, 0)
			world.lock = "no"
			world.copy({ text = "after" })
			helpers.assert_eq(#Owner.service().history.clips, 1)
		end)
	end)

	helpers.it("marks as sensitive a password field, an unknown field and a private window", function()
		with_history(nil, function(Owner, world)
			world.start()
			world.copy({ text = "plain" })
			world.verdict = "secure"
			world.copy({ text = "typed" })
			world.verdict = "unknown"
			world.copy({ text = "who knows" })
			world.verdict, world.title = "insecure", "Mozilla Firefox Private Browsing"
			world.copy({ text = "private" })
			local clips = Owner.service().history.clips
			helpers.assert_eq(#clips, 4)
			for index, sensitive in ipairs({ true, true, true, false }) do
				helpers.assert_eq(clips[index].sensitive == true, sensitive, "copy " .. index)
			end
		end)
	end)
end)

helpers.describe("clipboard history on Linux: the open window", function()
	helpers.it("tells the open window of each copy, until it closes", function()
		with_history(nil, function(Owner, world)
			world.start()
			local told = 0
			Owner.observe(function() told = told + 1 end)
			world.copy({ text = "seen" })
			helpers.assert_eq(told, 1)
			Owner.observe(nil)
			world.copy({ text = "not seen" })
			helpers.assert_eq(told, 1)
		end)
	end)
end)

helpers.describe("clipboard history on Linux: settings and session", function()
	helpers.it("stops watching and forgets when turned off, and starts again when turned on", function()
		with_history(nil, function(Owner, world)
			world.start()
			world.copy({ text = SECRET })
			world.pass(5)
			write(world.root .. "/config/config.toml", "[clipboard]\nhistory_enabled = false\n")
			Owner.refresh()
			world.pass(5)
			helpers.assert_eq(world.watching, false)
			helpers.assert_eq(#files_of(world.root .. "/state"), 0)
			helpers.assert_nil(world.key)
			write(world.root .. "/config/config.toml", "")
			Owner.refresh()
			helpers.assert_eq(world.watching, true)
			world.copy({ text = "new" })
			helpers.assert_eq(#Owner.service().history.clips, 1)
		end)
	end)

	helpers.it("does not watch when it starts turned off", function()
		with_history("[clipboard]\nhistory_enabled = false\n", function(_, world)
			world.start()
			helpers.assert_eq(world.starts, 0)
		end)
	end)

	helpers.it("applies a limit at once and nothing when the settings did not change", function()
		with_history(nil, function(Owner, world)
			world.start()
			local service = Owner.service()
			local calls, configure = 0, service.configure
			service.configure = function(...)
				calls = calls + 1
				return configure(...)
			end
			Owner.refresh()
			helpers.assert_eq(calls, 0)
			write(world.root .. "/config/config.toml", "[clipboard]\npictures_enabled = false\n")
			Owner.refresh()
			helpers.assert_eq(calls, 1)
			helpers.assert_eq(service.history.settings.pictures, false)
			helpers.assert_eq(world.starts, 1, "the same watch goes on")
		end)
	end)

	helpers.it("closes the window when the session leaves, and opens none until it is back", function()
		with_history(nil, function(Owner, world)
			world.start()
			helpers.assert_eq(Owner.is_away(), false)
			world.lock = "yes"
			Owner.session_left()
			helpers.assert_eq(world.closed, 1)
			helpers.assert_eq(Owner.is_away(), true)
			world.lock = "no"
			helpers.assert_eq(Owner.is_away(), false)
		end)
	end)

	helpers.it("starts once, and may be stopped twice", function()
		with_history(nil, function(Owner, world)
			world.start()
			helpers.assert_eq(pcall(world.start), false)
			Owner.stop()
			Owner.stop()
			helpers.assert_eq(world.watching, false)
			helpers.assert_eq(Owner.is_away(), true)
		end)
	end)
end)
