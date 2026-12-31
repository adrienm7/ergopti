--- tests/support/updater/backup_world.lua

--- ==============================================================================
--- MODULE: Configuration Backup World
--- DESCRIPTION:
--- The backup owner over an in-memory tree of files and folders whose ports the
--- tests replace one at a time, so each failure of the disk can be played.
--- ==============================================================================

local Core = require("updater.engine.config_backup.core")
local Json = require("core.text.engine.json")

local M = {}

M.ISO, M.STAMP = "2026-03-04T05:06:07Z", "20260304-050607"

--- The shared block, with change applied to a fresh copy.
function M.defaults(change)
	local block = { folder = "backups", manifest = "manifest.json", unfinished = "cut.json",
		kinds = { pre_install = "pre-install", pre_restore = "pre-restore" },
		include_extensions = { ".toml", ".JSON", ".lua" }, exclude_dirs = { "backups", "metrics" },
		personal_code = { extensions = { linux = { ".lua" } }, files = { "w.json" }, settings_file = "a.toml", switches = { "x.on" } } }
	if change then change(block) end
	return { config_backup = block }
end

local function parent(path)
	local head = path:match("^(.*)/[^/]*$")
	return head == "" and "/" or head
end

--- An in-memory tree. files maps a path to its bytes, dirs a path to its inode.
function M.tree(files)
	local tree = { files = {}, dirs = { ["/"] = 1 }, others = {}, made = 1 }
	function tree.add_dir(path)
		if not path or tree.dirs[path] then return end
		tree.add_dir(parent(path))
		tree.made = tree.made + 1
		tree.dirs[path] = tree.made
	end
	for path, content in pairs(files or {}) do
		tree.add_dir(parent(path))
		tree.files[path] = content
	end
	local function entries(dir)
		local out = {}
		local function collect(set, kind)
			for path in pairs(set) do
				if path ~= "/" and parent(path) == dir then out[#out + 1] = { name = path:match("[^/]*$"), kind = kind } end
			end
		end
		collect(tree.files, "file")
		collect(tree.dirs, "dir")
		collect(tree.others, "other")
		return out
	end
	local function put(path, content) tree.files[path] = content; return true end
	tree.io = {
		list = function(dir)
			if not tree.dirs[dir] then return nil, "absent" end
			return entries(dir)
		end,
		directory_status = function(path) return tree.dirs[path] and "present" or "absent" end,
		directory_identity = function(path) return { dev = 1, ino = tree.dirs[path] } end,
		read = function(path)
			local content = tree.files[path]
			if content == nil then return nil, "absent" end
			return content
		end,
		make_dir = function(path) tree.add_dir(path); return true end,
		make_dir_exclusive = function(path)
			if tree.dirs[path] then return nil, "exists" end
			tree.add_dir(path)
			return true
		end,
		create = put,
		replace = put,
		remove = function(path) tree.files[path] = nil; return true end,
	}
	return tree
end

--- An owner over a tree. options may replace roots, io ports, clock and rules.
--- @return table world { owner, tree, logs, said }
function M.world(options)
	options = options or {}
	local w = { tree = options.tree or M.tree({ ["/cfg/a.toml"] = "one" }), logs = {} }
	local logger = {}
	for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			w.logs[#w.logs + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
		end
	end
	for name, port in pairs(options.io or {}) do
		local real = w.tree.io[name]
		w.tree.io[name] = function(...) return port(real, ...) end
	end
	w.owner = Core.new({
		rules = assert(Core.rules(M.defaults(options.rules), "linux")),
		roots = options.roots or { { id = "config", dir = "/cfg" } },
		io = w.tree.io,
		json = options.json or { encode = Json.encode, decode = Json.decode },
		clock = options.clock or function() return { stamp = M.STAMP, iso = M.ISO } end,
		logger = logger,
		log = "tag",
	})
	function w.said(text) return table.concat(w.logs, "\n"):find(text, 1, true) ~= nil end
	return w
end

return M
