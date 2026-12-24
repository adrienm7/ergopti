--- tests/support/ai/install_files_world.lua

--- ==============================================================================
--- MODULE: User-Local Ollama Installation File Test World
--- DESCRIPTION:
--- An in-memory file system with its owner, and the stages of an installation
--- built on it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.ollama.install_files"
local PARENT = "/fixture/app"
local TARGET = PARENT .. "/ollama"
local STAGE_PREFIX, DOWNLOAD_PREFIX = PARENT .. "/.ollama-stage-", PARENT .. "/.ollama-download-"
local SHA = string.rep("a", 64)

local function pack(...) return { n = select("#", ...), ... } end

--- Loads a private copy with luv given, or absent.
local function load(luv)
	local restore = helpers.keep_loaded({ "luv" })
	local preload = package.preload.luv
	package.loaded.luv = nil
	package.preload.luv = function()
		if luv == nil then error("no native binding") end
		return luv
	end
	local ok, module = pcall(helpers.fresh_module, MODULE)
	package.preload.luv = preload
	restore()
	if not ok then error(module, 0) end
	return module
end

local Files = load()

--- An in-memory file system with its owner. Every call is recorded; replacing
--- one function of f.fs refuses or falsifies that call.
local function fixture(target)
	local f = { nodes = {}, calls = {}, open = {}, inode = 0, temporary = 0 }
	function f.node(path, kind, mode, uid)
		f.inode = f.inode + 1
		f.nodes[path] = { type = kind, uid = uid or 1000, mode = mode or 448, size = 0, dev = 7, ino = f.inode }
		return f.nodes[path]
	end
	f.node("/", "directory", 493, 0); f.node("/fixture", "directory", 493, 0)
	local function record(...) f.calls[#f.calls + 1] = { ... } end
	f.fs = {
		getuid = function() return 1000 end,
		fs_lstat = function(path)
			local value = f.nodes[path]
			if value == nil then return nil, "missing", "ENOENT" end
			if type(value) ~= "table" then return value end
			local copy = {}
			for key, item in pairs(value) do copy[key] = item end
			return copy
		end,
		fs_access = function(path, mode) record("access", path, mode); return true end,
		fs_mkdir = function(path, mode) record("mkdir", path, mode); f.node(path, "directory", mode); return true end,
		fs_mkdtemp = function(template)
			record("mkdtemp", template)
			f.temporary = f.temporary + 1
			local path = template:gsub("XXXXXX$", "u" .. f.temporary)
			f.node(path, "directory", 493)
			return path
		end,
		fs_open = function(path, flags, mode)
			record("open", path, flags, mode)
			f.node(path, "file", mode); f.open[9] = true
			return 9
		end,
		fs_close = function(fd) record("close", fd); f.open[fd] = nil; return true end,
		fs_chmod = function(path, mode) record("chmod", path, mode); f.nodes[path].mode = mode; return true end,
		fs_scandir = function(path)
			local names = {}
			for entry, value in pairs(f.nodes) do
				local name = entry:sub(#path + 2)
				if entry:sub(1, #path + 1) == path .. "/" and not name:find("/", 1, true) then names[#names + 1] = { name, value.type } end
			end
			table.sort(names, function(a, b) return a[1] < b[1] end)
			return { names = names, index = 0 }
		end,
		fs_scandir_next = function(iterator)
			iterator.index = iterator.index + 1
			local row = iterator.names[iterator.index]
			if row then return row[1], row[2] end
		end,
		fs_unlink = function(path) record("unlink", path); f.nodes[path] = nil; return true end,
		fs_rmdir = function(path) record("rmdir", path); f.nodes[path] = nil; return true end,
	}
	f.owner = assert(Files.new(target or TARGET, f.fs))
	--- The recorded calls of one kind.
	function f.made(kind)
		local rows = {}
		for _, call in ipairs(f.calls) do if call[1] == kind then rows[#rows + 1] = call end end
		return rows
	end
	return f
end

local function receipt(stdout) return { ok = true, exit_code = 0, stdout = stdout } end

--- A prepared installation whose archive holds three bytes.
local function prepared()
	local f = fixture()
	f.paths = assert(f.owner.prepare())
	f.nodes[f.paths.archive].size = 3
	f.asset = { bytes = 3, sha256 = SHA }
	f.sum = SHA .. "  " .. f.paths.archive .. "\0"
	return f
end

local function verified()
	local f = prepared()
	assert(f.owner.admit_checksum(f.asset, receipt(f.sum)))
	return f
end

--- Puts a complete runtime tree in the stage.
local function unpack_tree(f)
	f.node(f.paths.stage .. "/bin", "directory"); f.node(f.paths.stage .. "/bin/ollama", "file", 420)
	f.node(f.paths.stage .. "/lib", "directory"); f.node(f.paths.stage .. "/lib/ollama", "directory")
end

local function extracted()
	local f = verified()
	unpack_tree(f)
	assert(f.owner.admit_extraction(receipt()))
	return f
end

--- Moves the stage to its final name, as mv does.
local function publish(f)
	local moved = {}
	for path, value in pairs(f.nodes) do
		if path == f.paths.stage or path:sub(1, #f.paths.stage + 1) == f.paths.stage .. "/" then moved[path] = value end
	end
	for path, value in pairs(moved) do f.nodes[path] = nil; f.nodes[TARGET .. path:sub(#f.paths.stage + 1)] = value end
end

--- A retained installation, whose archive never has a path.
local function retained()
	local f = fixture()
	f.paths = assert(f.owner.prepare_retained())
	return f
end

local function yes() return true end

--- The falsified answers no acknowledged call may give.
local UNACKNOWLEDGED = { ["false"] = function() return false end, one = function() return 1 end,
	raised = function() error(true) end, detail = function() return true, "EIO" end }

--- Replaces one call for the paths a predicate picks.
local function override(f, name, picks, answer)
	local original = f.fs[name]
	f.fs[name] = function(path, ...)
		if picks(path) then return answer(path, ...) end
		return original(path, ...)
	end
end

local function exactly(expected) return function(path) return path == expected end end

return {
	PARENT = PARENT,
	TARGET = TARGET,
	STAGE_PREFIX = STAGE_PREFIX,
	DOWNLOAD_PREFIX = DOWNLOAD_PREFIX,
	SHA = SHA,
	pack = pack,
	load = load,
	Files = Files,
	fixture = fixture,
	receipt = receipt,
	prepared = prepared,
	verified = verified,
	unpack_tree = unpack_tree,
	extracted = extracted,
	publish = publish,
	retained = retained,
	yes = yes,
	UNACKNOWLEDGED = UNACKNOWLEDGED,
	override = override,
	exactly = exactly,
}
