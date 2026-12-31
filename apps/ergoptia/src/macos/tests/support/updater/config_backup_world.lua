--- tests/support/updater/config_backup_world.lua

--- ==============================================================================
--- MODULE: Configuration Backup World (macOS)
--- DESCRIPTION:
--- The real updater/engine/config_backup.lua over an in-memory disk, settings
--- store and logger: the FileSystem adapter, the directory listing, the paths
--- and hs.fs.mkdir are played, and each of their failures can be set by path.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

M.CONFIG = "/cfg"
M.EPOCH = 1772600767
M.ISO, M.STAMP = "2026-03-04T05:06:07Z", "20260304-050607"
M.LOG = "updater.engine.config_backup.core"

local DEFAULTS_PATH = helpers.shared("updater/data/defaults.json")

local function parent(path)
	local head = path:match("^(.*)/[^/]*$")
	return head == "" and "/" or head
end

local function add_dir(world, path)
	if path == "/" or world.dirs[path] then return end
	add_dir(world, parent(path))
	world.made = world.made + 1
	world.dirs[path] = world.made
end

-- The real directory calls accept trailing slashes; a file call is exact.
local function bare(dir)
	return (dir:gsub("(.)/+$", "%1"))
end

local function names_of(world, dir)
	dir = bare(dir)
	local names = { ".", ".." }
	for _, set in ipairs({ world.files, world.dirs }) do
		for path in pairs(set) do
			if path ~= "/" and parent(path) == dir then names[#names + 1] = path:match("[^/]*$") end
		end
	end
	return names
end

--- The failure a test set for one operation on one path, or nil.
local function failure(world, operation, path)
	local hook = world.fail[operation]
	if hook then return hook(path) end
end

local function mode_of(world, path)
	if world.dirs[path] then return { mode = "directory", dev = 7, ino = world.dirs[path] } end
	if world.files[path] then return { mode = "file", dev = 7, ino = 0 } end
end

local function file_system(world)
	local port = {}
	function port.path_status(path)
		local attributes = mode_of(world, path)
		if attributes then return "present", attributes end
		return "absent"
	end
	function port.directory_status(path)
		path = bare(path)
		if world.dirs[path] then return "present", {} end
		if world.files[path] then return "error", "input root is not a directory" end
		return "absent"
	end
	function port.followed_mode() return "absent" end
	function port.classify_no_follow(path)
		local attributes = mode_of(world, path)
		if attributes then return attributes, "ok" end
		return nil, "absent"
	end
	function port.read_with_status(path)
		local why = failure(world, "read", path)
		if why then return nil, "error", why end
		if world.files[path] then return world.files[path], "ok" end
		-- As the real adapter: a missing folder is an error it logs, a missing file is not
		if not world.dirs[parent(path)] then
			world.lines[#world.lines + 1] = "error core.fs.adapters.file_system missing path prefix: " .. parent(path)
			return nil, "error", "missing path prefix: " .. parent(path)
		end
		return nil, "absent"
	end
	function port.read_optional(path)
		if not world.files[path] and not world.dirs[parent(path)] then return nil, "absent" end
		return port.read_with_status(path)
	end
	function port.read(path)
		if path == DEFAULTS_PATH then
			local handle = assert(io.open(path, "rb"))
			local text = handle:read("*a")
			handle:close()
			return text
		end
		return world.files[path]
	end
	function port.create_if_absent(path, content)
		local why = failure(world, "create", path)
		if why then return false, "error", why end
		if world.files[path] then return false, "exists" end
		world.files[path] = content
		return true, "created"
	end
	function port.remove_exact(path)
		local why = failure(world, "remove", path)
		if why then return false, why end
		world.files[path] = nil
		return true
	end
	function port.write_if_unchanged(path, content, expected)
		world.writes[#world.writes + 1] = { path = path, content = content, expected = expected }
		local why = failure(world, "write", path)
		if why then return false, why end
		if expected.content ~= world.files[path] then return false, "changed meanwhile" end
		world.files[path] = content
		return true
	end
	return port
end

local function recording_logger(lines)
	local logger = {}
	for _, level in ipairs({ "trace", "debug", "info", "start", "success", "done", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
		end
	end
	return logger
end

local function new_world(options)
	local world = { files = {}, dirs = { ["/"] = 1 }, made = 1, fail = {}, lines = {}, writes = {},
		store = options.store or {}, config_dir = M.CONFIG }
	for path, content in pairs(options.files or {}) do
		add_dir(world, parent(path))
		world.files[path] = content
	end
	function world.said(line)
		for _, held in ipairs(world.lines) do if held == line then return true end end
		return false
	end
	function world.mkdir(path)
		if mode_of(world, path) then return nil, "File exists" end
		add_dir(world, path)
		return true
	end
	return world
end

local function install_fakes(world, options)
	package.loaded["core.logger.engine.logger"] = recording_logger(world.lines)
	package.loaded["core.fs.adapters.file_system"] = file_system(world)
	package.loaded["core.fs.engine.dir"] = { try_entries = function(dir)
		local why = failure(world, "entries", dir)
		if why then return {}, false, why end
		return names_of(world, dir), true
	end }
	package.loaded["core.fs.engine.paths"] = { shared = function(relative)
		if relative == "updater/data/defaults.json" then return DEFAULTS_PATH end
	end }
	package.loaded["settings.engine.paths"] = {
		get_config_dir = function() return world.config_dir end,
		ensure_dir = function(path)
			if failure(world, "ensure_dir", path) then return false end
			add_dir(world, path)
			return true
		end,
	}
	package.loaded["core.fs.adapters.json_codec"] = { encode = Json.encode,
		decode = options.decode or function(text) return Json.decode(text) end }
	package.loaded["core.fs.adapters.storage"] = {
		delete_exact = function(key) world.store[key] = nil; return true end,
		read_exact = function(key)
			if failure(world, "settings_read", key) then return false, nil end
			return true, world.store[key]
		end,
		set = function(key, value)
			if failure(world, "settings_set", key) then return false end
			world.store[key] = value
			return true
		end,
	}
end

--- Loads the real binding over a fresh world.
--- @param options table { files, store, decode }
--- @param body function fn(Backup, world, ports): ports() returns what the
---   driver hands the shared owner (io, clock, roots, json).
function M.with(options, body)
	local Core = require("updater.engine.config_backup.core")
	helpers.with_fresh_modules({ "updater.engine.config_backup", "updater.engine.config_backup.binding",
		"updater.engine.config_backup.core", "core.logger.engine.logger", "core.fs.adapters.file_system",
		"core.fs.engine.dir", "core.fs.engine.paths", "settings.engine.paths", "core.fs.adapters.json_codec",
		"core.fs.adapters.storage" }, function()
		local world, seen = new_world(options), {}
		install_fakes(world, options)
		package.loaded["updater.engine.config_backup.core"] = { rules = Core.rules, marker = Core.marker,
			new = function(built) seen.options = built; return Core.new(built) end }
		local previous = rawget(_G, "hs")
		_G.hs = { fs = { mkdir = world.mkdir } }
		local Backup = require("updater.engine.config_backup")
		local ok, err = xpcall(body, debug.traceback, Backup, world, function()
			assert(Backup.owner())
			return seen.options
		end)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

return M
