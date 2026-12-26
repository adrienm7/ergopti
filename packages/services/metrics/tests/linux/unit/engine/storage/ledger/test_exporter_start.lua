--- tests/unit/metrics/engine/storage/ledger/test_exporter_start.lua

--- ==============================================================================
--- MODULE: Ledger Exporter Start Tests (Linux)
--- DESCRIPTION:
--- Answers for what a start does with this device's folder: what it creates and
--- never overwrites, what refuses it, and when data.sql is extended or written
--- again from the store.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local World = require("tests.support.metrics.mutation.ledger_world")

local Version = require("metrics.engine.journal.ledger_version")
local HEADER = Version.header(World.DEVICE)

--- A ledger exported once, as a daemon that stopped leaves it.
local function exported(world, exporter)
	assert(exporter:prepare())
	World.add(world, 2)
	assert(World.run(exporter) == "idle")
end

helpers.describe("ledger start: the device folder", function()
	helpers.it("creates the identity, the Git exclusion and the first file", function()
		World.with(function(world, exporter, lines)
			helpers.assert_eq(exporter:prepare(), true)
			helpers.assert_eq(world.made, World.FOLDER)
			local identity = world.files[World.FOLDER .. "/device.json"]
			helpers.assert_eq(identity:sub(-1), "\n")
			helpers.assert_eq(require("core.text.engine.json").decode(identity), world.identity)
			helpers.assert_eq(world.files["/m/.gitignore"], world.Ledger.GITIGNORE)
			helpers.assert_eq(world.files[World.REBUILD], HEADER)
			helpers.assert_eq(exporter:status(), { path = World.FILE, device_id = World.DEVICE, rebuilding = true,
				cursor = 0 })
			helpers.assert_eq(Isolated.count(lines, "info", "(no ledger yet). [keystats.metrics_ledger]"), 1)
			helpers.assert_eq(Isolated.count(lines, "warn"), 0)
		end)
	end)

	helpers.it("overwrites neither an identity nor an exclusion already there", function()
		World.with(function(world, exporter)
			world.files["/m/.gitignore"], world.files[World.FOLDER .. "/device.json"] = "mine", "theirs"
			assert(exporter:prepare())
			helpers.assert_eq(world.files["/m/.gitignore"], "mine")
			helpers.assert_eq(world.files[World.FOLDER .. "/device.json"], "theirs")
		end)
	end)

	helpers.it("goes on without the Git exclusion, and says so", function()
		World.with(function(world, exporter, lines)
			world.fail.write = "/m/.gitignore.tmp"
			helpers.assert_eq(exporter:prepare(), true)
			helpers.assert_eq(Isolated.count(lines, "warn", "Git exclusion could not be written"), 1)
		end)
		World.with(function(world, exporter, lines)
			world.status["/m/.gitignore"] = "error"
			helpers.assert_eq(exporter:prepare(), true)
			helpers.assert_eq(world.files["/m/.gitignore"], nil, "an unreadable one is left alone")
			helpers.assert_eq(Isolated.count(lines, "warn"), 0)
		end)
	end)
end)

helpers.describe("ledger start: what refuses it", function()
	for label, case in pairs({
		["the folder cannot be made"] = { function(world) world.fail.mkdir = true end, "cannot create " .. World.FOLDER },
		["device.json cannot be written"] = { function(world) world.fail.write = World.FOLDER .. "/device.json.tmp" end,
			"cannot publish device.json" },
		["device.json is unreadable"] = { function(world) world.status[World.FOLDER .. "/device.json"] = "error" end,
			"device.json is unreadable" },
		["data.sql is unreadable"] = { function(world) world.files[World.FILE], world.fail.read = "x", true end,
			"data.sql is unreadable" },
		["no digest can be taken"] = { function(world) world.fail.digest = 1 end, "no digest here" },
		["the new file cannot be written"] = { function(world) world.fail.write = World.REBUILD end,
			"cannot start the ledger regeneration" },
		["the new file cannot be hashed"] = { function(world) world.fail.update = true end,
			"cannot start the ledger regeneration" },
	}) do
		helpers.it("is refused when " .. label, function()
			World.with(function(world, exporter)
				case[1](world)
				helpers.assert_eq({ exporter:prepare() }, { false, case[2] })
				helpers.assert_eq({ exporter:step() }, { "failed", "the ledger was not prepared" })
				exporter:request_rebuild()
				exporter:retry()
				helpers.assert_eq(exporter:status().rebuilding, false)
				helpers.assert_eq(exporter:status().failed, nil)
				helpers.assert_eq(world.files[World.FILE] == "x", label == "data.sql is unreadable")
			end)
		end)
	end

	helpers.it("reads only the head of a long file to know its version", function()
		World.with(function(world, exporter)
			world.files[World.FILE] = HEADER .. string.rep("x", 2 * Version.HEAD_BYTES)
			assert(exporter:prepare())
			helpers.assert_eq(world.ranges[1], { World.FILE, 0, Version.HEAD_BYTES })
		end)
		World.with(function(world, exporter)
			world.files[World.FILE] = "short"
			assert(exporter:prepare())
			helpers.assert_eq(world.ranges[1], { World.FILE, 0, 5 })
		end)
	end)
end)

helpers.describe("ledger start: extend or write again", function()
	helpers.it("extends the file whose recorded position matches, asking nothing again", function()
		World.with(function(world, exporter)
			exported(world, exporter)
			local again = World.ledger(world)
			assert(again:prepare())
			helpers.assert_eq(again:status().rebuilding, false)
			helpers.assert_eq(again:status().cursor, 2)
			World.add(world, 1)
			local before = world.files[World.FILE]
			helpers.assert_eq(World.run(again), "idle")
			helpers.assert_eq(world.files[World.FILE]:sub(1, #before), before)
			helpers.assert_true(world.files[World.FILE]:find("ROW 3;", 1, true) ~= nil)
		end)
	end)

	for label, spoil in pairs({
		["another device"] = function(meta, keys) meta[keys.device] = "linux-other" end,
		["no position"] = function(meta, keys) meta[keys.cursor] = nil end,
		["a position that is no number"] = function(meta, keys) meta[keys.cursor] = "x" end,
		["no size"] = function(meta, keys) meta[keys.size] = nil end,
		["another size"] = function(meta, keys) meta[keys.size] = "1" end,
		["no date"] = function(meta, keys) meta[keys.date] = nil end,
	}) do
		helpers.it("writes the file again over " .. label, function()
			World.with(function(world, exporter, lines)
				exported(world, exporter)
				spoil(world.meta, world.Ledger.META)
				local again = World.ledger(world)
				assert(again:prepare())
				helpers.assert_eq(again:status().rebuilding, true)
				helpers.assert_eq(Isolated.count(lines, "info", "its recorded size does not match"), 1)
				helpers.assert_eq(Isolated.count(lines, "warn"), 0)
				helpers.assert_eq(World.run(again), "idle")
				helpers.assert_true(world.files[World.FILE]:find("ROW 1;\nROW 2;", 1, true) ~= nil)
			end)
		end)
	end

	helpers.it("says when the recorded position cannot be decoded", function()
		World.with(function(world, exporter, lines)
			world.meta_lines = { "junk" }
			assert(exporter:prepare())
			helpers.assert_eq(Isolated.count(lines, "warn", "recorded position is malformed"), 1)
		end)
	end)

	helpers.it("writes the file again when a whole file is gone though its position is recorded", function()
		World.with(function(world, exporter)
			exported(world, exporter)
			world.files[World.FILE] = nil
			local again = World.ledger(world)
			assert(again:prepare())
			helpers.assert_eq(again:status().rebuilding, true)
		end)
	end)
end)
