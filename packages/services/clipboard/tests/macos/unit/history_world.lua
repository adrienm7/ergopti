--- tests/unit/clipboard/history_world.lua

--- ==============================================================================
--- MODULE: Clipboard History World (macOS tests)
--- DESCRIPTION:
--- A Mac for the clipboard history: a pasteboard with its change count, an
--- application in front, a Keychain, a clock whose timers fire when the test says,
--- a private folder on the real disk, and child processes that really run the
--- production scripts, openssl included.
---
--- FEATURES & RATIONALE:
--- 1. The scripts are run as they are, but for `base64 -D`, which GNU spells -d.
--- 2. What a child was started with is kept, so a test can look for a key there.
--- 3. Every log line is kept, so a test can look for what was copied there.
--- ==============================================================================

local M = {}

local Aes = require("core.crypto.aes_cbc")
local helpers = require("tests.helpers")
local Sha256 = require("core.crypto.engine.sha256")
local lfs = require("lfs")

local TEXT, PNG = "public.utf8-plain-text", "public.png"

-- Every module whose state or native handle belongs to one world.
local MODULES = { "clipboard.adapters.clipboard", "clipboard.adapters.history_files",
	"clipboard.adapters.history_pasteboard", "clipboard.adapters.own_writes", "clipboard.adapters.remote_copy", "clipboard.borrowers",
	"clipboard.engine.history_cipher", "clipboard.engine.history_owner", "clipboard.engine.history_place",
	"clipboard.engine.history_watcher", "clipboard.engine.service", "clipboard.ui.clipboard_history",
	"clipboard.ui.menu_history", "core.crypto.crypto", "core.events.wake_watcher", "core.fs.engine.dir",
	"platform.focus.running_application", "platform.focus.window_info" }

--- The whole of a file.
--- @param path string
--- @return string|nil
function M.bytes_of(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local bytes = file:read("*a")
	file:close()
	return bytes
end

--- Every file under a folder, by path.
--- @param folder string
--- @param out table|nil
--- @return table path -> bytes
function M.files_under(folder, out)
	out = out or {}
	if lfs.attributes(folder, "mode") ~= "directory" then return out end
	for name in lfs.dir(folder) do
		if name ~= "." and name ~= ".." then
			local path = folder .. "/" .. name
			if lfs.attributes(path, "mode") == "directory" then M.files_under(path, out) else out[path] = M.bytes_of(path) end
		end
	end
	return out
end

local function pasteboard_of(world)
	local board = { count = 1, data = {} }
	world.board = board
	local function replace(data)
		board.count, board.data = board.count + 1, data
		return true
	end
	return {
		changeCount = function() return board.count end,
		allContentTypes = function()
			local types = {}
			for uti in pairs(board.data) do types[#types + 1] = uti end
			return #types > 0 and { types } or {}
		end,
		getContents = function()
			world.reads = world.reads + 1
			return board.data[TEXT]
		end,
		readDataForUTI = function(_, uti)
			world.reads = world.reads + 1
			return board.data[uti]
		end,
		readImage = function() return { encodeAsURLString = function(_, _, kind)
			return "data:image/" .. kind:lower() .. ";base64," .. Aes.encode_base64("png of " .. board.data["public.tiff"])
		end } end,
		readAllData = function() return board.data end,
		setContents = function(text) return replace({ [TEXT] = text }) end,
		clearContents = function() replace({}) end,
		writeAllData = function(data) return replace(data) end,
		writeDataForUTI = function(uti, bytes, add)
			if not add then return replace({ [uti] = bytes }) end
			board.data[uti] = bytes
			return true
		end,
	}
end

--- The child that reads the copy of another device: it ends when the test says.
local function remote_child(world, arguments, on_done)
	local child = { count = tonumber(arguments[5]), uti = arguments[6], ended = false }
	world.fetches[#world.fetches + 1] = child
	--- The device answers, or not.
	function child.answer()
		local here = child.count == world.board.count and world.board.data[child.uti] ~= nil
		child.ended = true
		on_done(0, here and world.board.count .. "\n" or "\n", "")
	end
	return { start = function() return not world.no_children end,
		terminate = function() child.terminated = true; return true end }
end

--- Runs a spawned script for real, once its input is known.
local function spawner(world)
	return function(executable, arguments, on_done, on_chunk)
		if executable == "/usr/bin/osascript" then return remote_child(world, arguments, on_done) end
		local child = { arguments = arguments, input = "", private = true }
		world.children[#world.children + 1] = child
		local function launch()
			world.queue[#world.queue + 1] = function()
				local input_path, words = os.tmpname(), {}
				local input = assert(io.open(input_path, "wb"))
				input:write(child.input)
				input:close()
				for index, word in ipairs(arguments) do
					words[index] = "'" .. word:gsub("/usr/bin/base64 %-D", "/usr/bin/base64 -d"):gsub("'", "'\\''") .. "'"
				end
				local pipe = assert(io.popen(executable .. " " .. table.concat(words, " ") .. " < " .. input_path
					.. " 2>/dev/null; echo \"|$?\""))
				local out, code = pipe:read("*a"):match("^(.*)|(%d+)\n$")
				pipe:close()
				os.remove(input_path)
				-- hs.task cuts what a child says anywhere.
				for at = 1, on_chunk and #out or 0, 100 do on_chunk({}, out:sub(at, at + 99), "") end
				on_done(tonumber(code), on_chunk and "" or out, "")
			end
		end
		local started = false
		return {
			set_input = function(data)
				child.input = child.input .. data
				if started then launch() end
				return true
			end,
			start = function()
				started = true
				if not on_chunk then launch() end
				return not world.no_children
			end,
			close_input = function() return true end,
			terminate = function() return true end,
		}
	end
end

local function logger_of(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(_, text, ...) world.logs[#world.logs + 1] = string.format(text, ...) end
	end
	return logger
end

local function keychain_of(world)
	return {
		encrypt_async = function(id, text, done)
			world.keys[id] = text
			done(true, "keychain:" .. id)
		end,
		decrypt_async = function(reference, done)
			if world.keychain_refusal then return done(false, nil, world.keychain_refusal) end
			local text = world.keys[reference:match("^keychain:(.+)$")]
			if text then done(true, text) else done(false, nil, "absent") end
		end,
		delete_async = function(id, done)
			world.keys[id] = nil
			done(true)
		end,
	}
end

--- The clock, whose timers fire when the test says.
local function clock_of(world)
	return {
		after = function(seconds, fn)
			local timer = { at = world.now + seconds, fn = fn }
			world.timers[#world.timers + 1] = timer
			return timer, true
		end,
		every = function(seconds, fn)
			world.every = { seconds = seconds, fn = fn }
			return world.every, true
		end,
		cancel = function(timer)
			timer.cancelled = true
			if timer == world.every then world.every = nil end
			return true
		end,
		now = function() return world.now end,
		now_ns = function() return world.now * 1e9 end,
	}
end

--- The files, which really are on the disk.
local function file_system_of(world)
	return {
		exists = function(path) return lfs.attributes(path) ~= nil end,
		read_with_status = function(path)
			local text = M.bytes_of(path)
			if text == nil or world.unreadable then return nil, "error" end
			return text, "ok"
		end,
		write_private_if_unchanged = function(path, text)
			local file = assert(io.open(path, "wb"))
			file:write(text)
			file:close()
			return true
		end,
	}
end

--- The modules a test replaces.
local function stubs_of(world)
	return {
		["core.logger.engine.logger"] = logger_of(world),
		["core.logger.engine.shim"] = logger_of(world),
		["ai.engine.api.token_crypto"] = keychain_of(world),
		["core.process.adapters.shell_runner"] = {
			spawn = spawner(world),
			exec_checked = function(command) return os.execute(command) and "" or nil end,
		},
		["core.events.timer_scheduler"] = clock_of(world),
		["platform.focus.secure_field_detector"] = {
			refresh = function() world.classified = (world.classified or 0) + 1 end,
			isSecureField = function() return world.front.secure == true end,
			isSecureApp = function(name) return require("apps.engine.secure_apps").is_secure_app("macos", name) end,
		},
		["onboarding.adapters.accessibility_permission"] = {
			is_askable = function() return world.front.silent ~= true end,
			note_read = function() return false end,
		},
		["core.fs.adapters.file_system"] = file_system_of(world),
	}
end

--- What Hammerspoon gives of this Mac.
local function native_of(world)
	local function front_app()
		return { name = function() return world.front.name end, bundleID = function() return world.front.bundle end,
			pid = function() return world.front.pid end,
			activate = function() world.activated = (world.activated or 0) + 1; return true end }
	end
	local events = {}
	for index, name in ipairs({ "screensDidLock", "screensDidUnlock", "systemWillSleep", "systemDidWake",
		"sessionDidResignActive", "sessionDidBecomeActive" }) do events[name] = index end
	world.events = events
	events.new = function(fn)
		local watcher = {}
		function watcher:start() world.wakes[fn] = true; return self end
		function watcher:stop() world.wakes[fn] = nil; return self end
		return watcher
	end
	return {
		pasteboard = pasteboard_of(world),
		base64 = { encode = Aes.encode_base64, decode = Aes.decode_base64 },
		hash = { new = function()
			local context = { data = "" }
			function context:append(data) self.data = self.data .. data; return self end
			function context:finish() return self end
			function context:value() return (Sha256.digest(self.data):gsub(".", function(c) return string.format("%02x", c:byte()) end)) end
			return context
		end },
		fs = { attributes = function(path, name) return lfs.attributes(path, name) end, dir = lfs.dir },
		processInfo = { processID = 42 },
		application = { frontmostApplication = front_app },
		window = { focusedWindow = function() return { title = function() return world.front.title end, application = front_app } end },
		caffeinate = { watcher = events, sessionProperties = function() return { CGSSessionScreenIsLocked = world.locked == true } end },
	}
end

--- What a test does with the world.
local function drive(world)
	--- Someone else copies.
	function world.copy(data)
		if type(data) == "string" then data = { [TEXT] = data } end
		world.board.count, world.board.data = world.board.count + 1, data
	end
	--- The watcher looks once, when it is looking.
	function world.look() if world.every then world.every.fn() end end
	--- Copies, then looks.
	function world.see(data)
		world.copy(data)
		world.look()
	end
	--- Every timer up to `seconds` from now fires, then every child ends.
	function world.tick(seconds)
		world.now = world.now + (seconds or 2)
		for _ = 1, 10 do
			local due = {}
			for index = #world.timers, 1, -1 do
				if world.timers[index].at <= world.now then table.insert(due, 1, table.remove(world.timers, index)) end
			end
			for _, timer in ipairs(due) do if not timer.cancelled then timer.fn() end end
			local queue = world.queue
			world.queue = {}
			for _, child in ipairs(queue) do child() end
			if #due == 0 and #queue == 0 then break end
		end
	end
	--- The system tells of a lock, a sleep…
	function world.event(name)
		local told = {}
		for fn in pairs(world.wakes) do told[#told + 1] = fn end
		for _, fn in ipairs(told) do fn(world.events[name]) end
	end
	--- The texts the history holds, newest first.
	function world.texts()
		local texts = {}
		for index, clip in ipairs(require("clipboard.engine.history_owner").service().history.clips) do
			texts[index] = clip.picture and "[picture]" or clip.text
		end
		return texts
	end
	--- What start() is given.
	world.ports = { paused = function() return world.paused == true end }
	world.TEXT, world.PNG = TEXT, PNG
end

--- Runs a test in a new world.
--- @param options table|nil { stubs? = other modules to replace, modules? = other
---   modules to load again }
--- @param run function Receives the world: board, front (name, bundle, pid, title,
---   secure), logs, children, keys, reads, copy(data), look(), tick(), settle(),
---   event(name), ports.
function M.with(options, run)
	options = options or {}
	local home = os.tmpname()
	os.remove(home)
	assert(lfs.mkdir(home))
	local world = { home = home, reads = 0, logs = {}, children = {}, fetches = {}, keys = {}, queue = {}, timers = {}, wakes = {},
		now = 1767225600, front = { name = "Notes", bundle = "com.apple.Notes", pid = 7, title = "Ideas" } }
	local stubs = stubs_of(world)
	for name, stub in pairs(options.stubs or {}) do stubs[name] = stub end
	local hs_before, getenv, saved, names = _G.hs, os.getenv, {}, {}
	for name in pairs(stubs) do names[#names + 1] = name end
	for _, name in ipairs(MODULES) do names[#names + 1] = name end
	for _, name in ipairs(options.modules or {}) do names[#names + 1] = name end
	for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = stubs[name] end
	_G.hs = setmetatable(native_of(world), { __index = hs_before })
	-- luacheck: ignore 122
	os.getenv = function(name) if name == "HOME" then return home end return getenv(name) end
	drive(world)

	local ok, detail = xpcall(function() run(world) end, debug.traceback)
	os.getenv = getenv
	_G.hs = hs_before
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	os.execute("/bin/rm -rf '" .. home .. "'")
	if not ok then error(detail, 0) end
end

return M
