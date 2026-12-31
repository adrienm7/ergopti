--- tests/unit/metrics/engine/journal/test_log_manager_start_guards.lua

--- ==============================================================================
--- MODULE: Start Guard Tests
--- DESCRIPTION:
--- What a start creates on disk, which half-read identities it refuses, and what
--- it admits before it has fully succeeded.
---
--- FEATURES & RATIONALE:
--- 1. A start that trusts a half-read identity writes the user's history under
---    another computer's name; one that works too early counts rows it then drops.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged
local DEVICE = "/virtual/metrics/by_device/mine/device.json"

local function identity(device_id, host)
	return require("hs.json").encode({ device_id = device_id, host_signature = host })
end

--- Answers like the native call: one named attribute, or all of them.
local function folders()
	return {
		dir = function() return function() end end,
		attributes = function(path, name)
			local all = { mode = path:sub(-1) == "/" and "directory" or "file", size = 1 }
			if name then return all[name] end
			return all
		end,
	}
end





-- ==========================
-- ==========================
-- ======= 1/ Folders =======
-- ==========================
-- ==========================

helpers.describe("the folders of a start", function()
	helpers.it("create the folders whose state cannot be read", function()
		local commands = 0
		World.with(function(world)
			local fs = folders()
			local attributes = fs.attributes
			fs.attributes = function(path, name)
				if path:sub(-1) == "/" then error("directory") end
				return attributes(path, name)
			end
			world.hs = { fs = fs, execute = function(command)
				if command:find("mkdir", 1, true) then commands = commands + 1 end
				return "HOST-UUID-1234\n"
			end }
		end, function()
			helpers.assert_eq(commands, 4)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Identity =======
-- ===========================
-- ===========================

helpers.describe("the identity a start trusts", function()
	for _, case in ipairs({
		{ "in order", "01020304-0506-4708-890a-0b0c0d0e0f10", function(index) return index end },
		{ "the highest", "ffffffff-ffff-4fff-bfff-ffffffffffff", function(_, high) return high end },
	}) do
		helpers.it("shows each random byte once and its version, bytes " .. case[1], function()
			local random, drawn = math.random, 0
			math.random = function(_, high)
				if not high then return 0 end
				drawn = drawn + 1
				return case[3](drawn, high)
			end
			local ok, failure = pcall(World.with, nil, function(manager)
				helpers.assert_eq(manager.kept_cache_copies()[1]:match("^/virtual/cache/([^/]+)/"), case[2])
			end)
			math.random = random
			assert(ok, failure)
		end)
	end

	helpers.it("is not looked for beside the computers' folders", function()
		World.with(function(world)
			world.devices = { ".", "..", "mine" }
			world.files[DEVICE] = identity("mine", "HOST-UUID-1234")
			world.files["/virtual/metrics/by_device/./device.json"] = identity("folder", "HOST-UUID-1234")
			world.files["/virtual/metrics/by_device/../device.json"] = identity("parent", "HOST-UUID-1234")
		end, function(manager, world)
			helpers.assert_eq(world.initialised, true)
			helpers.assert_eq(manager.kept_cache_copies()[1]:match("^/virtual/cache/([^/]+)/"), "mine")
		end)
	end)
end)

helpers.describe("the answers a start refuses for its identity", function()
	helpers.it("name the folder it could not list, even without an error", function()
		World.with(function(world)
			world.hs = { fs = { attributes = function() return { mode = "file", size = 1 } end,
				dir = function() return nil end } }
		end, function(_, world)
			helpers.assert_eq(world.initialised, false)
			helpers.assert_true(logged(world, "error Cannot enumerate existing device identities") ~= nil)
		end)
	end)

	helpers.it("include a file whose reading ended in an error", function()
		World.with(function(world)
			world.devices = { "mine" }
			package.loaded["core.fs.adapters.file_system"].read_with_status = function()
				return identity("mine", "HOST-UUID-1234"), "error"
			end
		end, function(_, world)
			helpers.assert_eq({ world.initialised, #world.created }, { false, 0 })
		end)
	end)

	helpers.it("include a concurrent file whose reading ended in an error", function()
		local written
		World.with(function(world)
			package.loaded["core.fs.adapters.file_system"].read_with_status = function()
				return written, "error"
			end
			world.create = function(path, body)
				if not path:match("/device%.json$") then return true, "created" end
				written = body
				return false, "exists"
			end
		end, function(_, world)
			helpers.assert_eq(world.initialised, false)
			helpers.assert_true(logged(world, "error Concurrent device identity could not be owned") ~= nil)
		end)
	end)

	for _, receipt in ipairs({ { true, "error" }, { false, "created" }, { "yes", "created" }, { true, nil } }) do
		helpers.it("include the publication receipt " .. tostring(receipt[1]) .. "/" .. tostring(receipt[2]), function()
			World.with(function(world)
				world.create = function(path)
					if path:match("/device%.json$") then return receipt[1], receipt[2] end
					return true, "created"
				end
			end, function(_, world)
				helpers.assert_eq(world.initialised, false)
				helpers.assert_true(logged(world, "error Device identity publication did not commit") ~= nil)
			end)
		end)
	end
end)





helpers.describe("the hardware identifier of a start", function()
	helpers.it("is read from the system's own hardware report", function()
		local command
		World.with(function(world)
			world.hs = { execute = function(asked)
				if asked:find("ioreg", 1, true) then command = asked end
				return "HOST-UUID-1234\n"
			end }
		end, function() end)
		local source, filter = command:match("^(/usr/sbin/ioreg [^|]*)(|.*)$")
		helpers.assert_true(source:find("-c IOPlatformExpertDevice ", 1, true) ~= nil, source)
		local report = '    "IOPlatformSerialNumber" = "SERIAL"\n    "IOPlatformUUID" = "AB12-CD34"\n'
		local pipe = assert(io.popen("printf '%s' '" .. report .. "' " .. filter))
		local answer = pipe:read("*a")
		pipe:close()
		helpers.assert_eq(answer, "AB12-CD34\n")
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Before Success ====
-- ===============================
-- ===============================

--- Runs `during` in the middle of a start, once the journal is open.
local function in_the_middle(world, during)
	World.known_device(world)
	world.files[DEVICE] = identity("mine", "HOST-UUID-1234")
	package.loaded["metrics.engine.journal.sqlite_writer"].open_db = function()
		during(package.loaded["metrics.engine.journal.log_manager"])
		return true
	end
end

helpers.describe("a start that has not succeeded yet", function()
	helpers.it("admits no physical key", function()
		local press = { capture = "c1", device = "7", keycode = 4, app = "A", timestamp = "2026-03-04 10:00:00.000" }
		local answer
		World.with(function(world)
			world.capture = "c1"
			in_the_middle(world, function(manager) answer = manager.log_physical_press(press) end)
		end, function(manager)
			helpers.assert_eq({ answer, manager.log_physical_press(press) }, { false, true })
		end)
	end)

	helpers.it("ingests nothing when its timer rings while it is being started", function()
		World.with(function(world)
			world.native.start = function(self)
				self.running = true
				self.callback()
				return self
			end
		end, function(_, world)
			helpers.assert_eq({ world.initialised, world.reads }, { true, 0 })
			world.native.callback()
			helpers.assert_eq(world.reads, 1)
		end)
	end)

	helpers.it("does not read sealed rows again before a vault was opened", function()
		World.with(World.known_device, function(manager, world)
			world.rows["SELECT key FROM meta"] = { { key = "aggregate_unread:mine" } }
			manager.ingest_once()
			helpers.assert_eq({ #world.publications, world.reads }, { 0, 1 })
			manager.reread_sealed()
			manager.ingest_once()
			helpers.assert_eq({ #world.publications, world.reads }, { 1, 1 })
		end)
	end)
end)
