--- tests/unit/metrics/engine/storage/test_ledger_import_resume.lua

--- ==============================================================================
--- MODULE: Resuming Another Device's Ledger
--- DESCRIPTION:
--- A shared folder delivers a ledger in pieces, rewrites it, truncates it and
--- sometimes cannot be read at all. These cases state which rows reach the store,
--- which watermark is kept, how often a file is read again and what the log says.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.storage.import_world")
if not World.available then return end

local Import = require("metrics.engine.ledger_import")
local Digest = require("core.network.engine.openssl_digest")

local OTHER, row, batch = World.OTHER, World.row, World.batch

--- Runs a body with small step sizes, restored afterwards.
local function with_steps(verify, import, body)
	local saved_verify, saved_import = Import.VERIFY_BYTES_PER_STEP, Import.IMPORT_BYTES_PER_STEP
	Import.VERIFY_BYTES_PER_STEP = verify or saved_verify
	Import.IMPORT_BYTES_PER_STEP = import or saved_import
	local ok, reason = xpcall(body, debug.traceback)
	Import.VERIFY_BYTES_PER_STEP, Import.IMPORT_BYTES_PER_STEP = saved_verify, saved_import
	if not ok then error(reason, 0) end
end

--- A world holding one foreign device whose ledger has rows 1 and 2.
local function caught_up(options)
	local world = World.new(options)
	world.disk.add_device(OTHER)
	world.disk.ledger(OTHER, World.HEADER .. batch(row(1)) .. batch(row(2)))
	world.drain()
	helpers.assert_eq(world.ids(), "1,2")
	return world
end

--- The offsets read from the ledger since the last call.
local function offsets(world)
	local out = {}
	for _, read in ipairs(world.disk.reads) do out[#out + 1] = read.offset end
	world.disk.reads = {}
	return table.concat(out, ",")
end

local function replays(world)
	local found = 0
	for _, line in ipairs(world.infos) do
		if line:find("replaying from byte 0", 1, true) then found = found + 1 end
	end
	return found
end

helpers.describe("Importing a ledger in steps", function()
	it("applies only the appended bytes, and reads nothing of an unchanged ledger", function()
		local world = caught_up()
		local first = #world.disk.files[World.ROOT .. "/" .. OTHER .. "/data.sql"]
		helpers.assert_eq(world.watermark(), world.expected(first))
		offsets(world)
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(offsets(world), "", "an unchanged verified ledger is not read again")
		world.disk.append(OTHER, batch(row(3)))
		world.drain()
		helpers.assert_eq(offsets(world), "0," .. first, "the prefix is proved, then the new bytes applied")
		helpers.assert_eq(world.ids(), "1,2,3")
		helpers.assert_eq(world.watermark(), world.expected())
		helpers.assert_eq(replays(world), 0)
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(offsets(world), "", "the applied ledger is already verified")
	end)

	it("proves a long prefix a slice at a time and asks for another step meanwhile", function()
		local world = caught_up()
		local first = #world.disk.files[World.ROOT .. "/" .. OTHER .. "/data.sql"]
		world.disk.append(OTHER, batch(row(3)))
		offsets(world)
		with_steps(100, nil, function()
			local steps = 0
			while world.step() == "more" do steps = steps + 1 end
			helpers.assert_eq(steps, math.ceil(first / 100) - 1)
		end)
		for _, read in ipairs(world.disk.reads) do
			if read.offset < first then helpers.assert_true(read.length <= 100, "a verification slice") end
		end
		helpers.assert_eq(world.disk.reads[2].offset, 100, "the second step goes on where the first stopped")
		helpers.assert_eq(world.ids(), "1,2,3")
		helpers.assert_eq(replays(world), 0)
	end)

	it("starts the proof over when the file changes while it is being proved", function()
		local world = caught_up()
		world.disk.append(OTHER, batch(row(3)))
		offsets(world)
		with_steps(100, nil, function()
			helpers.assert_eq(world.step(), "more")
			world.disk.append(OTHER, batch(row(4)))
			helpers.assert_eq(world.step(), "more")
			helpers.assert_eq(offsets(world), "0,0", "the changed file is proved again from its start")
			world.drain()
		end)
		helpers.assert_eq(world.ids(), "1,2,3,4")
		helpers.assert_eq(world.watermark(), world.expected())
	end)

	it("applies a large ledger batch by batch, saying more until it is caught up", function()
		local world = World.new()
		world.disk.add_device(OTHER)
		local text = World.HEADER .. batch(row(1)) .. batch(row(2)) .. batch(row(3))
		world.disk.ledger(OTHER, text)
		local one = #(World.HEADER .. batch(row(1))) + 5
		with_steps(nil, one, function()
			helpers.assert_eq(world.step(), "more")
			helpers.assert_eq(world.ids(), "1")
			helpers.assert_eq(#world.rebuilds, 0, "no rebuild before the device is caught up")
			helpers.assert_eq(world.watermark(), world.expected(#(World.HEADER .. batch(row(1)))))
			world.drain()
		end)
		helpers.assert_eq(world.ids(), "1,2,3")
		helpers.assert_eq(world.watermark(), world.expected(#text))
		helpers.assert_eq(#world.rebuilds, 1)
	end)
end)

helpers.describe("Importing a ledger in steps, continued", function()
	it("reads a batch larger than a step whole, doubling what it reads", function()
		local world = World.new()
		world.disk.add_device(OTHER)
		local text = World.HEADER .. batch(row(1), row(2), row(3), row(4))
		world.disk.ledger(OTHER, text)
		with_steps(nil, 40, function() helpers.assert_eq(world.step(), "idle") end)
		helpers.assert_eq(world.ids(), "1,2,3,4")
		local lengths = {}
		for _, read in ipairs(world.disk.reads) do
			helpers.assert_true(read.offset + read.length <= #text, "never past the end of the file")
			lengths[#lengths + 1] = read.length
		end
		helpers.assert_eq(table.concat(lengths, ",", 1, 3), "40,40,80")
	end)

	it("leaves a torn tail for later and still rebuilds what landed", function()
		local world = World.new()
		world.disk.add_device(OTHER)
		world.disk.ledger(OTHER, World.HEADER .. "\nBEGIN TRANSACTION;\n" .. row(1))
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(world.value("SELECT count(*) FROM devices;"), "0")
		helpers.assert_eq(#world.warnings, 0)
		world.disk.append(OTHER, "\nCOMMIT;\n")
		world.drain()
		helpers.assert_eq(world.ids(), "1")
	end)

	it("says which device was applied, up to which byte", function()
		local world = caught_up()
		local size = #world.disk.files[World.ROOT .. "/" .. OTHER .. "/data.sql"]
		helpers.assert_eq(table.concat(world.debugs, "|"),
			"Foreign ledger " .. OTHER .. ": 2 statement(s) applied up to byte " .. size .. ".")
		helpers.assert_eq(table.concat(world.infos, "|"), "Imported the metrics of device " .. OTHER .. ".")
	end)
end)

helpers.describe("A ledger that is no longer the one imported", function()
	it("replays a truncated ledger from byte 0", function()
		local world = caught_up()
		world.disk.ledger(OTHER, World.HEADER .. batch(row(9)))
		world.drain()
		helpers.assert_eq(replays(world), 1)
		helpers.assert_eq(world.ids(), "1,2,9")
		helpers.assert_eq(world.watermark(), world.expected())
	end)

	it("replays when the stored digest is missing or is no digest", function()
		for _, stored in ipairs({ "NULL", "''", "'abc'", "'" .. string.rep("z", 64) .. "'" }) do
			local world = caught_up()
			assert(World.sqlite(world.db, "UPDATE devices SET imported_data_sql_sha256=" .. stored .. ";"))
			world.disk.append(OTHER, batch(row(3)))
			offsets(world)
			world.drain()
			helpers.assert_eq(replays(world), 1, stored)
			helpers.assert_eq(offsets(world), "0", "nothing of the unprovable prefix is read before the replay")
			helpers.assert_eq(world.watermark(), world.expected(), stored)
			helpers.assert_eq(world.ids(), "1,2,3")
		end
	end)

	it("takes a digest another driver stored in capitals", function()
		local world = caught_up()
		assert(World.sqlite(world.db, "UPDATE devices SET imported_data_sql_sha256=upper(imported_data_sql_sha256);"))
		world.disk.append(OTHER, batch(row(3)))
		world.drain()
		helpers.assert_eq(replays(world), 0)
		helpers.assert_eq(world.ids(), "1,2,3")
	end)

	it("proves again a ledger rewritten without changing its length", function()
		local world = caught_up()
		world.disk.ledger(OTHER, World.HEADER .. batch(row(7)) .. batch(row(8)))
		world.drain()
		helpers.assert_eq(replays(world), 1)
		helpers.assert_eq(world.ids(), "1,2,7,8")
	end)
end)

helpers.describe("A read or a write that fails", function()
	it("imports nothing on a short or failed read, and everything at the next one", function()
		for _, fail in ipairs({ function(bytes) return bytes:sub(2) end, function() return nil end }) do
			local world = World.new()
			world.disk.add_device(OTHER)
			world.disk.ledger(OTHER, World.HEADER .. batch(row(1)))
			world.disk.fail.range = fail
			helpers.assert_eq(world.step(), "idle")
			helpers.assert_eq(#world.scripts, 0)
			helpers.assert_eq(#world.rebuilds, 0)
			world.disk.fail.range = nil
			world.drain()
			helpers.assert_eq(world.ids(), "1")
		end
	end)

	it("keeps the watermark when the prefix cannot be read, without replaying", function()
		for _, fail in ipairs({ function(bytes) return bytes:sub(2) end, function() return nil end }) do
			local world = caught_up()
			local before = world.watermark()
			world.disk.append(OTHER, batch(row(3)))
			world.disk.fail.range = fail
			helpers.assert_eq(world.step(), "idle")
			helpers.assert_eq(world.watermark(), before)
			world.disk.fail.range = nil
			world.drain()
			helpers.assert_eq(replays(world), 0)
			helpers.assert_eq(world.ids(), "1,2,3")
		end
	end)

	it("imports nothing while no digest can be made", function()
		local broken = { on = false }
		local function stream()
			if broken.on then return nil end
			return Digest.stream()
		end
		local world = caught_up({ digest_stream = stream })
		world.disk.append(OTHER, batch(row(3)))
		broken.on = true
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(world.ids(), "1,2")
		local fresh = World.new({ digest_stream = stream })
		fresh.disk.add_device(OTHER)
		fresh.disk.ledger(OTHER, World.HEADER .. batch(row(1)))
		helpers.assert_eq(fresh.step(), "idle")
		helpers.assert_eq(#fresh.scripts, 0)
	end)

	it("writes nothing when the digest of the new bytes fails", function()
		for _, broken in ipairs({ "update", "digest" }) do
			local world = World.new({ digest_stream = function()
				local stream = Digest.stream()
				local copy = stream.copy
				stream.copy = function()
					local clone = copy()
					clone[broken] = function() return nil end
					return clone
				end
				return stream
			end })
			world.disk.add_device(OTHER)
			world.disk.ledger(OTHER, World.HEADER .. batch(row(1)))
			helpers.assert_eq(world.step(), "idle", broken)
			helpers.assert_eq(#world.scripts, 0, broken)
		end
	end)
end)

helpers.describe("A read or a write that fails, continued", function()
	it("says once that the store refused rows, then applies them with the right digest", function()
		local world = caught_up()
		world.disk.append(OTHER, batch(row(3)))
		world.fail.exec = "INSERT OR IGNORE INTO events_system"
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(table.concat(world.warnings, "|"),
			"Foreign ledger " .. OTHER .. " not imported: the store refused its rows.")
		world.fail.exec = nil
		world.drain()
		helpers.assert_eq(world.ids(), "1,2,3")
		helpers.assert_eq(world.watermark(), world.expected())
		helpers.assert_eq(replays(world), 0)
	end)

	it("imports nothing while the watermark cannot be read", function()
		for _, case in ipairs({ { fail = "imported_data_sql_size" }, { lines = { "garbage" } } }) do
			local world = World.new()
			world.disk.add_device(OTHER)
			world.disk.ledger(OTHER, World.HEADER .. batch(row(1)))
			world.fail.query = case.fail
			world.answer = case.lines and { match = "imported_data_sql_size", lines = case.lines }
			helpers.assert_eq(world.step(), "idle")
			helpers.assert_eq(#world.scripts, 0)
			world.fail.query, world.answer = nil, nil
			world.drain()
			helpers.assert_eq(world.ids(), "1")
		end
	end)

	it("names the ledger and the byte of a refused statement", function()
		local world = World.new()
		world.disk.add_device(OTHER)
		world.disk.ledger(OTHER, World.HEADER .. batch("DELETE FROM meta;"))
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(world.step(), "idle")
		helpers.assert_eq(#world.warnings, 1)
		helpers.assert_true(world.warnings[1]:find(OTHER .. " not imported: its ledger holds statement outside", 1, true) ~= nil)
		helpers.assert_eq(#world.scripts, 0)
	end)
end)
