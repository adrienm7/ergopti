--- tests/unit/metrics/engine/storage/ledger/test_export_contract.lua

--- ==============================================================================
--- MODULE: Ledger Export Contract Tests (Linux)
--- DESCRIPTION:
--- Exports a row of every raw table of the real store, keeps appending without
--- writing the file again, touches nothing when there is nothing new, and
--- refuses a table or an identity that would corrupt the ledger.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local Ledger = require("metrics.engine.ledger")
local Store = require("tests.support.metrics.ledger_store")
local World = require("tests.support.metrics.mutation.ledger_world")

local RAW = { "events_typing", "events_app_switch", "events_window_switch", "events_shortcut", "events_system",
	"events_hotstring", "events_session", "events_llm", "events_network", "events_roi", "events_window_topo",
	"events_av", "events_clipboard" }

--- A row of one table with every required column filled.
local function insert(db, table_name, id)
	local names, values = {}, {}
	for name, kind, required in Store.sqlite(db, "SELECT name, type, \"notnull\" FROM pragma_table_info('"
		.. table_name .. "');"):gmatch("([^|\n]+)|([^|\n]*)|(%d)\n") do
		local value = name == "device_id" and "'" .. Store.DEVICE .. "'" or name == "id" and tostring(id)
			or name == "date" and "'2026-11-05'" or (kind == "TEXT" and "'x'" or "0")
		if required == "1" then names[#names + 1], values[#values + 1] = name, value end
	end
	assert(Store.sqlite(db, "PRAGMA ignore_check_constraints=ON; INSERT INTO " .. table_name .. " (" .. table.concat(names, ",") .. ") VALUES ("
		.. table.concat(values, ",") .. ");"))
end

helpers.describe("ledger export: what it covers", function()
	if not Store.available then return end

	helpers.it("renders a row of every raw table, in id order", function()
		local dir = Store.temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = Store.new_store(db)
		for index, table_name in ipairs(RAW) do insert(db, table_name, index) end
		local rows = Ledger.decode_rows(store.query_rows(Ledger.export_query(Store.DEVICE, 0, Ledger.ROWS_PER_STEP)))
		helpers.assert_eq(#rows, #RAW)
		for index, row in ipairs(rows) do
			helpers.assert_eq(row.id, index)
			helpers.assert_true(row.sql:find("INSERT OR IGNORE INTO " .. RAW[index] .. " (", 1, true) == 1, row.sql)
		end
		require("tests.support.metrics.engine.storage.real_store").remove(dir)
	end)

	helpers.it("refuses a table whose statement would not start with this device and an id", function()
		for _, columns in ipairs({ { "device_id", "date" }, { "date", "id" } }) do
			table.insert(Ledger.RAW_TABLES, { table = "events_bad", columns = columns })
			local ok, why = pcall(Ledger.export_query, Store.DEVICE, 0, 1)
			table.remove(Ledger.RAW_TABLES)
			helpers.assert_eq(ok, false)
			helpers.assert_true(why:find("starts with device_id, id", 1, true) ~= nil, why)
		end
	end)

	helpers.it("needs an identity whose id can be a folder", function()
		for _, case in ipairs({ { nil, "needs an identity" }, { {}, "needs an identity" },
			{ { identity = "x" }, "needs an identity" },
			{ { identity = { device_id = "../x" }, metrics_dir = "/m" }, "safe device id" } }) do
			local ok, why = pcall(Ledger.new, case[1])
			helpers.assert_eq(ok, false)
			helpers.assert_true(why:find(case[2], 1, true) ~= nil, why)
		end
	end)

	helpers.it("names the vault record and keeps today's log out of a synced folder", function()
		helpers.assert_true(type(Ledger.VAULT_META) == "string" and Ledger.VAULT_META ~= "")
		helpers.assert_true(("\n" .. Ledger.GITIGNORE):find("\ntoday.log\n", 1, true) ~= nil, Ledger.GITIGNORE)
	end)

	helpers.it("takes a date that is no day for no new day", function()
		local text, _, date = Ledger.frame({ { id = 1, date = "soon", sql = "A;" } },
			{ cursor = 0, date = "2026-11-05" }, "N")
		helpers.assert_eq(date, "2026-11-05")
		helpers.assert_eq(text:find("rollover", 1, true), nil)
	end)
end)

helpers.describe("ledger export: appending", function()
	local function published(body)
		World.with(function(world, exporter, lines)
			assert(exporter:prepare())
			World.add(world, 1)
			assert(World.run(exporter) == "idle")
			body(world, exporter, lines)
		end)
	end

	helpers.it("appends slice after slice without ever writing the file again", function()
		published(function(world, exporter, lines)
			for _ = 1, 2 do
				World.add(world, 1)
				helpers.assert_eq(World.run(exporter), "idle")
				helpers.assert_eq(exporter:status().rebuilding, false)
				helpers.assert_eq(exporter:status().cursor, #world.rows)
			end
			helpers.assert_eq(Isolated.count(lines, "info", "Regenerating"), 1)
			local _, found = world.files[World.FILE]:gsub("ROW %d;", "")
			helpers.assert_eq(found, 3)
		end)
	end)

	helpers.it("takes 500 rows a slice", function()
		published(function(world, exporter)
			World.add(world, 501)
			helpers.assert_eq(exporter:step(), "more")
			helpers.assert_eq(exporter:status().cursor, 501)
			helpers.assert_eq(exporter:step(), "idle")
			helpers.assert_eq(exporter:status().cursor, 502)
		end)
	end)

	helpers.it("writes and commits nothing when there is nothing new", function()
		published(function(world, exporter)
			world.fail.append, world.fail.commit = true, true
			world.files[World.FILE] = world.files[World.FILE] .. "a sync tool wrote"
			helpers.assert_eq({ exporter:step() }, { "idle" })
			helpers.assert_eq(exporter:status().rebuilding, false)
		end)
	end)

	helpers.it("keeps a refusal through a rewrite asked for, until the retry", function()
		published(function(world, exporter, lines)
			world.malformed = true
			World.add(world, 1)
			assert(exporter:step() == "failed")
			world.malformed = false
			exporter:request_rebuild()
			helpers.assert_eq(exporter:step(), "failed")
			exporter:retry()
			helpers.assert_eq(Isolated.count(lines, "info", "retrying after a refusal"), 1)
			helpers.assert_eq(World.run(exporter), "idle")
		end)
	end)
end)
