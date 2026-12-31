--- tests/unit/metrics/engine/storage/test_ledger_import_devices.lua

--- ==============================================================================
--- MODULE: Which Devices Are Imported And Rebuilt
--- DESCRIPTION:
--- The metrics folder holds folders of other machines, this one's own, stray
--- files and half-written descriptors. These cases state which are read, what
--- the devices table keeps of them, when their statistics are rebuilt and when
--- sealed rows are read again.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.storage.import_world")
if not World.available then return end

local Import = require("metrics.engine.ledger_import")

local OTHER, row, batch = World.OTHER, World.row, World.batch
local PENDING = "SELECT count(*) FROM meta WHERE key LIKE 'linux_ledger_import_pending:%';"
local UNREAD = "SELECT group_concat(value) FROM meta WHERE key LIKE 'linux_ledger_unread:%';"

local function device(world, id, fields, kind)
	world.disk.add_device(id, fields, kind)
	world.disk.ledger(id, World.HEADER .. batch(row(1, id)))
end

local function rev(world)
	return world.value("SELECT value FROM meta WHERE key='rev';")
end

helpers.describe("The folders of the metrics folder", function()
	it("imports every other device in name order and reports those rebuilt once", function()
		local world = World.new()
		device(world, "mac-b")
		device(world, "mac-a", { os = '"windows"' })
		local status, rebuilt = world.step()
		helpers.assert_eq(status, "idle")
		helpers.assert_eq(table.concat(rebuilt, ","), "mac-a,mac-b")
		status, rebuilt = world.step()
		helpers.assert_eq(#rebuilt, 0, "a caught-up device is not rebuilt again")
		helpers.assert_eq(#world.rebuilds, 2)
	end)

	it("says more while any device still has bytes to apply, whatever its place", function()
		local world = World.new()
		device(world, "a-large")
		world.disk.ledger("a-large", World.HEADER .. batch(row(1, "a-large")) .. batch(row(2, "a-large")))
		device(world, "b-small")
		local saved = Import.IMPORT_BYTES_PER_STEP
		Import.IMPORT_BYTES_PER_STEP = #(World.HEADER .. batch(row(1, "a-large"))) + 3
		local ok, status, rebuilt = pcall(world.step)
		Import.IMPORT_BYTES_PER_STEP = saved
		assert(ok, status)
		helpers.assert_eq(status, "more")
		helpers.assert_eq(table.concat(rebuilt, ","), "b-small")
	end)

	it("answers idle with nothing rebuilt when the folder cannot be listed", function()
		local world = World.new()
		world.disk.fail.list = true
		local status, rebuilt = world.step()
		helpers.assert_eq(status, "idle")
		helpers.assert_eq(#rebuilt, 0)
	end)

	it("never touches a file, its own folder or a name that is no device id", function()
		local world = World.new()
		device(world, World.LOCAL)
		device(world, "notes.txt", nil, "file")
		device(world, "bad name")
		world.step()
		helpers.assert_eq(#world.disk.stats, 0)
		helpers.assert_eq(world.value("SELECT count(*) FROM events_system;"), "0")
		helpers.assert_eq(#world.warnings, 0)
	end)

	it("stays silent about a folder without a ledger or with an empty one", function()
		local world = World.new()
		world.disk.add_device("empty")
		world.disk.ledger("empty", "")
		world.disk.add_device("none")
		world.disk.put(World.ROOT .. "/empty/device.json", "{")
		world.disk.put(World.ROOT .. "/none/device.json", "{")
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(#world.warnings, 0)
		helpers.assert_eq(#world.scripts, 0)
	end)
end)

helpers.describe("The folders of the metrics folder, continued", function()
	it("says why a folder's device.json keeps its ledger out, once per reason", function()
		local world = World.new()
		device(world, OTHER)
		local path = World.ROOT .. "/" .. OTHER .. "/device.json"
		local function last() return world.warnings[#world.warnings] end
		world.disk.fail.read = true
		world.step()
		world.step()
		helpers.assert_eq(#world.warnings, 1)
		helpers.assert_eq(last(), "Ledger of device " .. OTHER .. " not imported: its device.json is unreadable.")
		world.disk.fail.read = false
		for _, text in ipairs({ "{", "7", '"x"', '{"device_id":"else","os":"darwin"}', "{}" }) do
			world.disk.put(path, text)
			world.step()
		end
		helpers.assert_eq(#world.warnings, 2)
		helpers.assert_eq(last(),
			"Ledger of device " .. OTHER .. " not imported: its device.json does not identify the folder.")
		world.disk.put(path, World.descriptor(OTHER, { os = '"beos"' }))
		world.step()
		helpers.assert_eq(last(), "Ledger of device " .. OTHER .. " not imported: its device.json names no known OS.")
		helpers.assert_eq(world.value("SELECT count(*) FROM events_system;"), "0")
	end)

	it("records what the descriptor says of the device, and safe values for the rest", function()
		local world = World.new()
		device(world, "full", { os = '"linux"', name = '"Tom\'s PC"', os_version = '"6.1"',
			host_signature = '"sig"', created_at = '"2026-01-02 03:04:05.000"' })
		device(world, "bare", { os = '"darwin"' })
		device(world, "odd", { os = '"windows"', name = "7", os_version = "7", host_signature = "[]", created_at = "7" })
		world.drain()
		local function stored(id)
			return world.value("SELECT name || '/' || os || '/' || os_version || '/' || host_signature || '/' || created_at "
				.. "|| '/' || updated_at FROM devices WHERE device_id='" .. id .. "';")
		end
		helpers.assert_eq(stored("full"), "Tom's PC/linux/6.1/sig/2026-01-02 03:04:05.000/" .. World.NOW)
		helpers.assert_eq(stored("bare"), "?/darwin///" .. World.NOW .. "/" .. World.NOW)
		helpers.assert_eq(stored("odd"), "/windows///" .. World.NOW .. "/" .. World.NOW)
	end)
end)

helpers.describe("Rebuilding a caught-up device", function()
	it("installs the rebuilt statistics, lifts the pending mark and moves the revision", function()
		local world = World.new({ rebuild = function(id)
			return "INSERT OR REPLACE INTO meta(key,value) VALUES('rebuilt:" .. id .. "','yes');", 0
		end })
		device(world, OTHER)
		assert(World.sqlite(world.db, "INSERT OR REPLACE INTO meta(key,value) VALUES('rev','4');"))
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(world.value("SELECT value FROM meta WHERE key LIKE 'rebuilt:%';"), "yes")
		helpers.assert_eq(world.value(PENDING), "0")
		helpers.assert_eq(rev(world), "5")
	end)

	it("keeps the mark and names the failure when the rebuild cannot be made", function()
		local cases = {
			{ function() error("broken row", 0) end, "(broken row)" },
			{ function() return nil, "no walker" end, "(no walker)" },
		}
		for _, case in ipairs(cases) do
			local world = World.new({ rebuild = case[1] })
			device(world, OTHER)
			local _, rebuilt = world.step()
			world.step()
			helpers.assert_eq(#rebuilt, 0)
			helpers.assert_eq(world.value(PENDING), "1")
			helpers.assert_eq(table.concat(world.warnings, "|"),
				"Ledger of device " .. OTHER .. " not imported: its aggregates cannot be rebuilt " .. case[2] .. ".")
		end
	end)

	it("tries again after the store refused the rebuilt statistics, and can say so anew later", function()
		local world = World.new()
		device(world, OTHER)
		local refusal = "Ledger of device " .. OTHER .. " not imported: the store refused its rebuilt aggregates."
		world.fail.exec = "SELECT 1;"
		local _, rebuilt = world.step()
		helpers.assert_eq(#rebuilt, 0)
		helpers.assert_eq(world.value(PENDING), "1")
		world.fail.exec = nil
		_, rebuilt = world.step()
		helpers.assert_eq(rebuilt[1], OTHER)
		world.disk.append(OTHER, batch(row(2)))
		world.fail.exec = "SELECT 1;"
		world.step()
		helpers.assert_eq(table.concat(world.warnings, "|"), refusal .. "|" .. refusal)
	end)

	it("does not rebuild while the pending mark cannot be read", function()
		local world = World.new()
		device(world, OTHER)
		world.fail.query = "linux_ledger_import_pending"
		local _, rebuilt = world.step()
		helpers.assert_eq(#rebuilt, 0)
		helpers.assert_eq(#world.rebuilds, 0)
	end)
end)

helpers.describe("Rebuilding a caught-up device, continued", function()
	it("records the keys tried on sealed rows, and clears them once all are read", function()
		local sealed = { count = 2 }
		local world = World.new({ rebuild = function() return "SELECT 1;", sealed.count end })
		world.keys = "aaaa'b"
		device(world, OTHER)
		world.drain()
		helpers.assert_eq(world.value(UNREAD), "aaaa'b")
		helpers.assert_eq(world.warnings[1], "Device " .. OTHER
			.. ": 2 sealed row(s) no key opens here; the recovery code of its vault opens them.")
		sealed.count = 1
		world.disk.append(OTHER, batch(row(2)))
		world.drain()
		helpers.assert_eq(#world.warnings, 2, "one sealed row is still reported")
		sealed.count = 0
		world.disk.append(OTHER, batch(row(3)))
		world.drain()
		helpers.assert_eq(world.value(UNREAD), "")
		helpers.assert_eq(#world.warnings, 2)
	end)

	it("records the sealed rows even when the rebuilt statistics end with a comment", function()
		local world = World.new({ rebuild = function() return "SELECT 1; -- no row could be read", 1 end })
		world.keys = "aaaa"
		device(world, OTHER)
		world.drain()
		helpers.assert_eq(world.value(UNREAD), "aaaa")
		helpers.assert_eq(world.value(PENDING), "0")
	end)

	it("reads sealed devices again only when this device holds other keys", function()
		local world = World.new({ rebuild = function(id) return "SELECT 1;", id == OTHER and 1 or 0 end })
		world.keys = "aaaa"
		device(world, OTHER)
		device(world, "open-device")
		world.drain()
		helpers.assert_eq(world.importer:reread(), true)
		world.drain()
		helpers.assert_eq(#world.rebuilds, 2, "the same keys are not tried twice")
		world.keys = "aaaa,b'b"
		helpers.assert_eq(world.importer:reread(), true)
		helpers.assert_eq(world.value("SELECT group_concat(key) FROM meta WHERE key LIKE 'linux_ledger_import_pending:%';"),
			"linux_ledger_import_pending:" .. OTHER)
		world.drain()
		helpers.assert_eq(#world.rebuilds, 3)
		helpers.assert_eq(world.value(UNREAD), "aaaa,b'b")
		world.fail.exec = "linux_ledger_import_pending"
		helpers.assert_eq(world.importer:reread(), false)
	end)
end)

helpers.describe("The importer's own requirements", function()
	it("refuses to be created without a metrics folder", function()
		for _, opts in ipairs({ false, "x", {}, { metrics_dir = 1 } }) do
			local ok, reason = pcall(Import.new, opts or nil)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(reason):find("the importer needs a metrics folder", 1, true) ~= nil, tostring(reason))
		end
	end)

	it("measures a ledger file, and only a file, for the daemon", function()
		local ports = Import.native_ports()
		local Store = require("tests.support.metrics.ledger_store")
		local dir = Store.temp_dir()
		local path = dir .. "/data.sql"
		local handle = assert(io.open(path, "wb"))
		handle:write("abc")
		handle:close()
		local stat = ports.stat(path)
		helpers.assert_eq(stat.size, 3)
		helpers.assert_true(type(stat.ino) == "number" and stat.ino > 0)
		helpers.assert_true(stat.mtime:match("^%d+%.%d%d%d%d%d%d%d%d%d$") ~= nil, stat.mtime)
		helpers.assert_nil(ports.stat(dir), "a folder is no ledger")
		helpers.assert_nil(ports.stat(dir .. "/absent"))
		os.remove(path)
		os.remove(dir)
	end)

	it("measures a ledger on a file system that dates nothing", function()
		local real = require("luv")
		local undated = setmetatable({ fs_stat = function() return { type = "file", size = 3, ino = 7 } end }, { __index = real })
		package.loaded.luv = undated
		local ok, stat = pcall(function() return Import.native_ports().stat("data.sql") end)
		package.loaded.luv = real
		assert(ok, stat)
		helpers.assert_eq(stat, { size = 3, ino = 7, mtime = "" })
	end)
end)
