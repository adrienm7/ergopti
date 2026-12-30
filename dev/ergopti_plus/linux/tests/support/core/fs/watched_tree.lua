--- tests/support/core/fs/watched_tree.lua

--- ==============================================================================
--- MODULE: Watched Tree Fixture for the File Watchers Tests
--- DESCRIPTION:
--- Loads a private core/fs/engine/file_watchers.lua over a real temporary
--- folder, with the clock, the keyboard-quiet answer, the native watch handles
--- and the log in the test's hands.
---
--- FEATURES & RATIONALE:
--- 1. The folder is real, so what a stat, a listing or a `date` answers is
---    never invented. Only the delivery of the watch events is scripted: a case
---    chooses which event arrives and when, without a wait.
--- 2. The three hosts are the three bindings a Linux machine can have: "luv"
---    (inotify), "posix" (luaposix, polling) and "shell" (neither, polling).
--- 3. The folder is outside /tmp, whose .lua files the watchers ignore.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")

local M = {}

local MODULE = "core.fs.engine.file_watchers"
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }
local DEPENDENCIES = { "core.fs.adapters.file_system", "core.fs.engine.native_directory", "core.fs.engine.source_tree",
	"core.process.adapters.shell_runner", "core.lifecycle.engine.reload.gate", "diagnostics.engine.runtime_log",
	"core.logger.engine.monotonic" }

--- A parent folder the .lua filter does not treat as system noise.
--- @return string
local function outside_tmp()
	local base = os.getenv("TMPDIR")
	if base and base ~= "" and not (base .. "/"):find("^/tmp/") then return base end
	return "/var/tmp"
end

--- Removes a folder and everything in it, without following a link.
--- @param path string
local function remove_tree(path)
	local stat = luv.fs_lstat(path)
	if not stat then return end
	if stat.type ~= "directory" then assert(luv.fs_unlink(path)); return end
	local request = assert(luv.fs_scandir(path))
	while true do
		local name = luv.fs_scandir_next(request)
		if not name then break end
		remove_tree(path .. "/" .. name)
	end
	assert(luv.fs_rmdir(path))
end

--- The luaposix calls the watchers use, answered from the real folder: a stat
--- of the link itself and a listing that holds "." and "..".
--- @return table posix
local function posix_port()
	return {
		stat = function(path)
			local stat = luv.fs_lstat(path)
			if not stat then return nil, "No such file or directory", 2 end
			return { type = stat.type == "file" and "regular" or stat.type, dev = stat.dev, ino = stat.ino,
				mtime = { sec = stat.mtime.sec, nsec = stat.mtime.nsec } }
		end,
		dir = function(path)
			local request, detail = luv.fs_scandir(path)
			if not request then return nil, detail end
			local names = { ".", ".." }
			while true do
				local name = luv.fs_scandir_next(request)
				if not name then break end
				names[#names + 1] = name
			end
			return names
		end,
	}
end

--- The libuv calls the watchers use: real metadata, scripted watch handles.
--- @param world table
--- @return table luv
local function luv_port(world)
	local port = { constants = {}, fs_stat = luv.fs_stat, fs_lstat = luv.fs_lstat, fs_opendir = luv.fs_opendir }
	function port.new_fs_event()
		local handle = { stops = 0, closes = 0 }
		world.handles[#world.handles + 1] = handle
		return handle
	end
	function port.fs_event_start(handle, path, flags, callback)
		assert(type(flags) == "table" and type(callback) == "function", "fs_event_start arity")
		handle.path, handle.flags, handle.fire = path, flags, callback
		if world.on_start then
			local answer = { world.on_start(path, handle) }
			if answer[1] == "refuse" then return answer[2], answer[3] end
		end
		handle.started = true
		return 0
	end
	function port.fs_event_stop(handle)
		handle.stops = handle.stops + 1
		if world.on_stop then return world.on_stop(handle) end
		return 0
	end
	function port.close(handle, callback)
		handle.closes = handle.closes + 1
		if world.on_close then return world.on_close(handle, callback) end
		handle.closed = true
		callback()
	end
	return port
end

--- Adds the file calls of a world: each names its path from the world's root.
--- @param world table
local function add_files(world)
	function world.at(name) return name == "" and world.root or world.root .. "/" .. name end
	function world.mkdir(name) assert(luv.fs_mkdir(world.at(name), 448)); return world.at(name) end
	--- Sets a file's own timestamp, so no case waits for the clock to move.
	function world.date(name, seconds) assert(luv.fs_utime(world.at(name), seconds, seconds)) end
	function world.write(name, seconds)
		local file = assert(io.open(world.at(name), "w"))
		assert(file:write(name)); assert(file:close())
		world.date(name, seconds or 100)
		return world.at(name)
	end
	function world.link(target, name) assert(luv.fs_symlink(target, world.at(name))); return world.at(name) end
	function world.rename(from, to) assert(luv.fs_rename(world.at(from), world.at(to))) end
	function world.remove(name) remove_tree(world.at(name)) end
end

--- A path as the armed lists name it: from the root, "." for the root itself.
--- @param world table
--- @param path string
--- @return string
local function relative(world, path)
	if path == world.root then return "." end
	local inside = world.root .. "/"
	if path:sub(1, #inside) == inside then return path:sub(#inside + 1) end
	return path
end

--- Adds the reading and the delivery of the native watch handles.
--- @param world table
local function add_watches(world)
	local function is_live(handle) return handle.started and not handle.closed end
	--- Watch handles that were started and not closed.
	function world.armed()
		local paths = {}
		for _, handle in ipairs(world.handles) do
			if is_live(handle) then paths[#paths + 1] = relative(world, handle.path) end
		end
		table.sort(paths)
		return paths
	end
	--- Every live handle on a path.
	local function live_on(name)
		local found = {}
		for _, handle in ipairs(world.handles) do
			if handle.path == world.at(name) and is_live(handle) then found[#found + 1] = handle end
		end
		assert(#found > 0, "no live handle on " .. world.at(name))
		return found
	end
	--- The last live handle on a path.
	function world.handle(name)
		local found = live_on(name)
		return found[#found]
	end
	--- Delivers one event to every live handle on a path.
	function world.emit(name, filename, events, err)
		for _, handle in ipairs(live_on(name)) do handle.fire(err, filename, events) end
	end
end

--- Adds the start, the clock and the log of a world.
--- @param world table
local function add_session(world)
	--- Moves the clock and runs the daemon's periodic step.
	function world.pump(milliseconds)
		world.now = world.now + (milliseconds or 0)
		world.watcher.pump()
		return world.reloads
	end
	--- Pumps once past the edit window and answers how many reloads that made.
	function world.settle()
		local before = world.reloads
		world.pump(500)
		return world.reloads - before
	end
	function world.start(start_options)
		local merged = { now_ms = function() return world.now end, input_quiet = function() return world.quiet end,
			on_reload = function() world.reloads = world.reloads + 1 end }
		for name, value in pairs(start_options) do merged[name] = value end
		return world.watcher.start(merged)
	end
	--- The texts logged at one level.
	function world.logged(level)
		local texts = {}
		for _, record in ipairs(world.records) do if record.level == level then texts[#texts + 1] = record.text end end
		return texts
	end
end

--- A logger that keeps each record of a world.
--- @param world table
--- @return table logger
local function recording_logger(world)
	local logger = {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(owner, format, ...)
			world.records[#world.records + 1] = { level = level, owner = owner, text = string.format(format, ...) }
		end
	end
	return logger
end

--- The modules a world replaces; false makes one impossible to require.
--- @param world table
--- @param options table See M.run.
--- @return table replaced
local function replacements(world, options)
	local replaced = { ["core.logger.engine.shim"] = recording_logger(world), luv = false, posix = false }
	if options.backend == "luv" then replaced.luv = luv_port(world) end
	if options.backend == "posix" then replaced.posix = posix_port() end
	for _, name in ipairs({ "luv", "posix" }) do
		if options[name] and not replaced[name] then replaced[name] = {} end
		for method, native in pairs(options[name] or {}) do replaced[name][method] = native or nil end
	end
	for name, module in pairs(options.modules or {}) do replaced[name] = module end
	return replaced
end

--- Loads a private watchers module on the replaced ones, then puts them back.
--- @param replaced table
--- @return boolean loaded
--- @return any watcher The module, or the error.
local function load_watcher(replaced)
	-- Loaded on the real bindings first: only the watchers meet the replaced ones.
	for _, name in ipairs(DEPENDENCIES) do require(name) end
	local names, preloads = {}, {}
	for name in pairs(replaced) do names[#names + 1] = name; preloads[name] = package.preload[name] end
	local restore = helpers.keep_loaded(names)
	for name, module in pairs(replaced) do
		package.loaded[name] = module or nil
		if not module then package.preload[name] = function() error("module '" .. name .. "' not found") end end
	end
	local loaded, watcher = pcall(helpers.fresh_module, MODULE)
	for _, name in ipairs(names) do package.preload[name] = preloads[name] end
	restore()
	return loaded, watcher
end

--- Refuses a record nobody could use in a report: from another module, or whose
--- reason was lost on the way.
--- @param world table
local function assert_records(world)
	for _, record in ipairs(world.records) do
		assert(record.owner == "file_watchers", "a record names its module: " .. tostring(record.owner))
		for _, lost in ipairs({ "%f[%w]nil%f[%W]", " %(%s*%)", "refused: [^%a]", ": %.$", "': /", "reconciliation refused: %S*%.lua:%d+:", "Change detected %([^%a]" }) do
			assert(not record.text:find(lost), "a record lost its reason: " .. record.text)
		end
	end
end

--- Opens a world, runs a case in it and removes everything it made.
--- @param options table { backend, luv?, posix?, modules?, tmp? }: extra or
---   replaced native calls (false removes one) and replaced modules.
--- @param body function Receives the world.
function M.run(options, body)
	local parent = options.tmp and "/tmp" or outside_tmp()
	local world = { now = 1000, quiet = true, reloads = 0, sources = 0, handles = {}, records = {} }
	world.root = assert(luv.fs_mkdtemp(parent .. "/watched_tree_XXXXXX"))
	add_files(world)
	add_watches(world)
	add_session(world)
	local ok, err = load_watcher(replacements(world, options))
	if ok then
		world.watcher = err
		ok, err = xpcall(function() body(world); assert_records(world) end, function(message) return debug.traceback(message, 2) end)
		world.on_start, world.on_stop, world.on_close = nil, nil, nil
		pcall(world.watcher.stop)
	end
	remove_tree(world.root)
	if not ok then error(err, 0) end
end

--- Runs a case on a personal folder p/{a.toml,note.txt,sub/b.toml}.
--- @param options table|nil World options, plus `prepare` (runs before the
---   start) and `suffix` (added to the folder's path).
--- @param body function Receives the started world.
function M.run_personal(options, body)
	local merged = { backend = "luv" }
	for name, value in pairs(options or {}) do merged[name] = value end
	M.run(merged, function(world)
		world.mkdir("p"); world.mkdir("p/sub")
		world.write("p/a.toml"); world.write("p/note.txt"); world.write("p/sub/b.toml")
		if merged.prepare then merged.prepare(world) end
		world.started = world.start({ personal_dir = world.at("p") .. (merged.suffix or "") })
		body(world)
	end)
end

return M
