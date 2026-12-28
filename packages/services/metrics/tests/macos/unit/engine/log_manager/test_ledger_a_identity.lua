--- tests/unit/metrics/engine/log_manager/test_ledger_a_identity.lua

--- ==============================================================================
--- MODULE: Ledger Device Identity And Folder Tests
--- DESCRIPTION:
--- What a start publishes about this computer, which folders it creates, when it
--- refuses to open the history, and what it never overwrites.
---
--- FEATURES & RATIONALE:
--- 1. A wrong identity or a replaced cache loses the history the user built.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_manager = require("tests.unit.metrics.engine.journal.manager_fixture")
local World = require("tests.support.metrics.log_manager_recovery_world")

local UUID = "ABCDEF01-2345-6789-ABCD-EF0123456789"
local DUMP = '"IOPlatformSerialNumber" = "C02XXXXXXXXX"\n"IOPlatformUUID" = "' .. UUID .. '"\n'

--- Starts a manager for a computer with no identity yet.
--- @param setup function|nil Receives (world) before init.
--- @param body function Receives (manager, world, published identity).
local function first_start(setup, body)
	with_manager(function(manager, world)
		local created
		for _, file in ipairs(world.created) do
			if file.path:find("/device.json", 1, true) then created = file.body end
		end
		body(manager, world, created and require("hs.json").decode(created))
	end, setup)
end

local function host(world, port)
	world.hs = world.hs or {}
	world.hs.host = port
end





-- ====================================
-- ====================================
-- ======= 1/ What Is Published =======
-- ====================================
-- ====================================

helpers.describe("the identity of a new computer", function()
	helpers.it("carries the computer's name and system version", function()
		first_start(function(world)
			host(world, { localizedName = function() return "Desk Mac" end,
				operatingSystemVersionString = function() return "Version 15.2" end })
		end, function(_, _, identity)
			helpers.assert_eq({ identity.name, identity.os_version }, { "Desk Mac", "Version 15.2" })
		end)
	end)

	helpers.it("names a plain Mac when the system tells nothing", function()
		first_start(function(world) host(world, {}) end, function(_, _, identity)
			helpers.assert_eq({ identity.name, identity.os_version }, { "Mac", "" })
		end)
	end)

	helpers.it("is tied to the hardware identifier, not to the whole hardware report", function()
		first_start(function(world)
			world.hs = { execute = function(command)
				-- The system only narrows the report when the command filters it.
				if command:find("IOPlatformUUID", 1, true) and command:find("awk", 1, true) then return UUID .. "\n" end
				return DUMP
			end }
		end, function(_, _, identity)
			helpers.assert_eq(identity.host_signature, UUID)
		end)
	end)

	helpers.it("notes in the log that the hardware identifier was read on the spot", function()
		local log
		first_start(function(world) World.record_logs(world); log = world end, function()
			helpers.assert_true(World.logged(log, "debug Hardware UUID not prefetched") ~= nil)
		end)
	end)

	for _, case in ipairs({
		{ "raises", function(command) if command:find("ioreg", 1, true) then error("no shell") end return "" end },
		{ "answers nothing", function() return nil end },
	}) do
		helpers.it("falls back to the computer name when the hardware read " .. case[1], function()
			first_start(function(world)
				world.hs = { execute = case[2] }
				host(world, { localizedName = function() return "Desk Mac" end })
			end, function(_, _, identity)
				helpers.assert_eq(identity.host_signature, "fallback:Desk Mac")
			end)
		end)
	end
end)

helpers.describe("a start whose identity cannot be published", function()
	for _, case in ipairs({
		{ "cannot be encoded", function(world)
			local json = require("hs.json")
			world.hs = { json = { decode = json.decode, encode = function(value)
				if type(value) == "table" and value.host_signature then error("cannot encode") end
				return json.encode(value)
			end } }
		end },
		{ "cannot be written", function(world)
			world.create = function(path)
				if path:find("/device.json", 1, true) then error("read-only folder") end
				return true, "created"
			end
		end },
		{ "is refused by the folder", function(world)
			world.create = function(path)
				if path:find("/device.json", 1, true) then return false, "error" end
				return true, "created"
			end
		end },
		{ "cannot be read back from the winner", function(world)
			world.create = function(path)
				if not path:find("/device.json", 1, true) then return true, "created" end
				world.files[path] = false
				return false, "exists"
			end
		end },
		{ "lost to an unrelated one", function(world)
			world.create = function(path)
				if not path:find("/device.json", 1, true) then return true, "created" end
				world.files[path] = '{"device_id":"x","host_signature":"y"}'
				return false, "exists"
			end
		end },
	}) do
		helpers.it("refuses to start cleanly when the identity " .. case[1], function()
			local logs
			with_manager(function(_, world)
				helpers.assert_eq(world.initialised, false)
				helpers.assert_nil(World.logged(logs, "M.init() raised"))
			end, function(world)
				World.record_logs(world)
				logs = world
				case[2](world)
			end)
		end)
	end
end)





-- ====================================
-- ====================================
-- ======= 2/ Folders And Cache =======
-- ====================================
-- ====================================

--- A file system holding the folders `present`; it records every shell command.
local function folders(world, present)
	world.commands = {}
	world.hs = {
		execute = function(command)
			world.commands[#world.commands + 1] = command
			local made = command:match("^/bin/mkdir %-p '(.*)'$")
			if made then present[made] = true end
			return "HOST-UUID-1234\n"
		end,
		fs = {
			attributes = function(path, name)
				if name ~= nil and name ~= "mode" then error("unknown attribute " .. name) end
				local mode = path:sub(-1) == "/" and (present[path] and "directory") or "file"
				if not mode then return nil end
				if name then return mode end
				return { mode = mode, size = 1 }
			end,
			dir = function(path)
				if not present[path] then error("no such directory") end
				return function() end
			end,
		},
	}
end

local function mkdirs(world)
	local count = 0
	for _, command in ipairs(world.commands) do
		if command:find("mkdir", 1, true) then count = count + 1 end
	end
	return count
end

--- Starts with a legacy cache left in TMPDIR and records every rename.
local function with_legacy(current_exists, body)
	local getenv, rename = os.getenv, os.rename
	local renames = {}
	os.getenv = function(name) if name == "TMPDIR" then return "/legacy/" end return getenv(name) end
	os.rename = function(from, to) renames[#renames + 1] = { from, to }; return true end
	local ok, failure = pcall(with_manager, function() body(renames) end, function(world)
		World.record_logs(world)
		world.attributes = function(path)
			if path:find("-journal", 1, true) then return nil end
			if path:find("^/virtual/cache/.*db%.sqlite$") and not current_exists then return nil end
			return { mode = "file", size = 1 }
		end
	end)
	os.getenv, os.rename = getenv, rename
	if not ok then error(failure, 0) end
end

helpers.describe("the folders of the history at start", function()
	helpers.it("creates the missing ones and can then list the devices", function()
		with_manager(function(_, world)
			helpers.assert_eq(world.initialised, true)
			helpers.assert_true(mkdirs(world) >= 3)
		end, function(world) folders(world, {}) end)
	end)

	helpers.it("runs no shell for folders that already exist", function()
		with_manager(function(_, world)
			helpers.assert_eq({ world.initialised, mkdirs(world) }, { true, 0 })
		end, function(world)
			local present = setmetatable({}, { __index = function() return true end })
			folders(world, present)
		end)
	end)

	helpers.it("never moves an old cache over the current one", function()
		with_legacy(true, function(renames) helpers.assert_eq(#renames, 0) end)
	end)

	helpers.it("adopts the old cache when there is no current one", function()
		with_legacy(false, function(renames)
			helpers.assert_eq(#renames, 1)
			helpers.assert_true(renames[1][1]:find("/legacy/", 1, true) == 1)
		end)
	end)
end)
