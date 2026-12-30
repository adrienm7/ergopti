--- tests/support/menu/ui/recoverable_move_world_mut.lua

--- ==============================================================================
--- MODULE: Recoverable Move World
--- DESCRIPTION:
--- Builds the hard-link move capability over an inode table whose every probe is
--- journaled and can be scripted by its rank, and names its native calls.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local SOURCE, BACKUP = "/link/config.toml", "/link/config.toml.bak"
local NATIVE, NATIVE_BACKUP = "/real/config.toml", "/real/config.toml.bak"
local ERROR = "error|menu_file_moves|"
local INFO = "info|menu_file_moves|"

--- Describes one inode.
local function file(ino, content, mode, dev)
	return { mode = mode or "file", dev = dev or 7, ino = ino, content = content or "bytes" }
end

--- Builds one mover over a scripted file system.
--- `world.nodes` maps native paths; `world.probes[n]` replaces the n-th
--- classification, as a table { attributes, status, detail } or a function.
local function build(world)
	world = world or {}
	world.journal = {}
	world.nodes = world.nodes or { [NATIVE] = file(101) }
	world.probes = world.probes or {}
	world.resolved = world.resolved or { [SOURCE] = NATIVE, [BACKUP] = NATIVE_BACKUP }
	local probes = 0
	local function log(entry) world.journal[#world.journal + 1] = entry end
	local function reply(script, mutate)
		if script == nil then mutate(); return true end
		if script.act then mutate() end
		if script.hook then script.hook() end
		if script.raise then error(script.raise, 0) end
		return script.value, script.detail
	end
	world.fs = {
		read_with_status = function(path)
			log("read:" .. path)
			if world.read then return world.read(path) end
			local node = world.nodes[path]
			if node == nil then return nil, "absent" end
			return node.content, "ok"
		end,
		classify_no_follow = function(path)
			probes = probes + 1
			log("stat:" .. path)
			local scripted = world.probes[probes]
			if type(scripted) == "function" then scripted = scripted(path) end
			if scripted then return scripted[1], scripted[2], scripted[3] end
			local node = world.nodes[(world.links or world.resolved)[path] or path]
			if node == nil then return nil, "absent" end
			return { mode = node.mode, dev = node.dev, ino = node.ino }, "ok"
		end,
		acquire_write_locks = function(paths)
			log("lock:" .. table.concat(paths, ","))
			if world.acquire then return world.acquire() end
			world.locks = { resolved_paths = world.resolved }
			return world.locks, true
		end,
		release_write_locks = function(locks)
			log("unlock:" .. tostring(rawequal(locks, world.locks)))
			return reply(table.remove(world.releases or {}, 1), function() end)
		end,
		hard_link_create_only = function(source, destination)
			log("link:" .. source .. ">" .. destination)
			return reply(table.remove(world.links_replies or {}, 1), function()
				world.nodes[destination] = world.nodes[source]
			end)
		end,
		remove_exact = function(path)
			log("remove:" .. path)
			return reply(table.remove(world.removes or {}, 1), function() world.nodes[path] = nil end)
		end,
	}
	local module
	module, world.logs = World.load("menu.ui.transactions.recoverable_file_moves",
		{ ["core.fs.adapters.file_system"] = world.fs })
	world.module = module
	world.mover = module.create({ backup_path = function(path)
		log("reserve:" .. path)
		return BACKUP
	end })
	--- Restarts the probe ranks and empties both journals.
	function world.clear()
		probes = 0
		world.probes = {}
		World.take(world.journal)
		World.take(world.logs)
	end
	return world
end

--- Builds a world whose capture succeeded, with empty journals.
local function captured(world)
	world = build(world)
	world.entry = world.mover.capture(SOURCE)
	helpers.assert_eq(world.entry.capture_valid, true)
	world.clear()
	return world
end

--- Builds a world whose file already moved to its recovery path.
local function moved(world)
	world = captured(world)
	helpers.assert_eq(world.mover.move(world.entry), true)
	world.clear()
	return world
end

local PAIR = { "stat:" .. NATIVE, "stat:" .. NATIVE_BACKUP }
local LINK, REMOVE = "link:" .. NATIVE .. ">" .. NATIVE_BACKUP, "remove:" .. NATIVE
local RELINK, REREMOVE = "link:" .. NATIVE_BACKUP .. ">" .. NATIVE, "remove:" .. NATIVE_BACKUP

--- Flattens call names and call lists into one expected journal.
local function sequence(...)
	local joined = {}
	for _, part in ipairs({ ... }) do
		if type(part) == "string" then joined[#joined + 1] = part
		else for _, entry in ipairs(part) do joined[#joined + 1] = entry end end
	end
	return joined
end

-- Every refusal of a native mutation, with the detail its log line carries.
local REFUSALS = {
	{ { value = false, detail = "busy" }, "busy." },
	{ { value = false }, "native refusal." },
	{ {}, "native refusal." },
	{ { value = 1 }, "1." },
	{ { raise = "native raise" }, "native raise <traceback>" },
	-- A port that raises a literal true must not pass for its acknowledgement.
	{ { raise = true }, "true." },
}

--- Copies one scripted reply, adding fields.
local function with(script, fields)
	local copy = {}
	for key, value in pairs(script) do copy[key] = value end
	for key, value in pairs(fields) do copy[key] = value end
	return copy
end

M.SOURCE = SOURCE
M.BACKUP = BACKUP
M.NATIVE = NATIVE
M.NATIVE_BACKUP = NATIVE_BACKUP
M.ERROR = ERROR
M.INFO = INFO
M.PAIR = PAIR
M.LINK = LINK
M.REMOVE = REMOVE
M.RELINK = RELINK
M.REREMOVE = REREMOVE
M.REFUSALS = REFUSALS
M.file = file
M.build = build
M.captured = captured
M.moved = moved
M.sequence = sequence
M.with = with

return M
