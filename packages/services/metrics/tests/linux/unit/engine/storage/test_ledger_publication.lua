--- tests/unit/metrics/engine/storage/test_ledger_publication.lua

--- ==============================================================================
--- MODULE: Linux Metrics Ledger Publication
--- DESCRIPTION:
--- A regenerated data.sql takes the old one's place only once it is flushed and
--- read back whole, and a stop after any step leaves a whole ledger that the next
--- start completes.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local Ledger = require("metrics.engine.ledger")
local Store = require("tests.support.metrics.ledger_store")
local sqlite, new_store, insert_rows, dump = Store.sqlite, Store.new_store, Store.insert_rows, Store.dump
local make_ledger, run_to_idle, read, replay = Store.make_ledger, Store.run_to_idle, Store.read, Store.replay

--- What can go wrong with a regenerated file, by the file ports that show it.
local DAMAGE = {
	["a refused flush"] = function(fs, native, rebuild_path)
		fs.sync = function(path, done)
			if path == rebuild_path then return done(false) end
			return native.sync(path, done)
		end
	end,
	["a changed byte"] = function(fs, native, rebuild_path)
		fs.sync = function(path, done)
			if path == rebuild_path then
				local handle = assert(io.open(path, "r+b"))
				handle:seek("set", 400)
				handle:write("\0")
				handle:close()
			end
			return native.sync(path, done)
		end
	end,
	["a refused rename"] = function(fs) fs.rename = function() return false end end,
}

--- Stops a publication after `cut` steps, then starts again.
--- @return boolean finished Whether it was done before the cut.
local function stop_after(cut)
	local dir = Store.temp_dir()
	local db = dir .. "/metrics.sqlite"
	local store = new_store(db)
	local last = insert_rows(db, 1, "2026-11-05")
	local ledger = make_ledger(dir, store)
	assert(ledger:prepare())
	run_to_idle(ledger)
	local before = read(ledger.path)
	assert(sqlite(db, "UPDATE events_typing SET text='enc:v1:cipher';"))
	ledger:request_rebuild()
	local status
	for step = 1, cut do
		status = ledger:step()
		if status == "idle" then break end
		-- Rows committed while the new file is checked
		if step == 2 then insert_rows(db, last + 1, "2026-11-06") end
		require("luv").run("once")
	end
	local text = read(ledger.path)
	helpers.assert_true(text == before or text:find("'enc:v1:cipher'", 1, true) ~= nil, "cut " .. cut)
	helpers.assert_eq(text:sub(-8), "COMMIT;\n", "cut " .. cut)
	local reopened = make_ledger(dir, store)
	assert(reopened:prepare())
	-- The caller records a rebuild only once it is done, and asks again otherwise
	if text == before then reopened:request_rebuild() end
	run_to_idle(reopened)
	helpers.assert_eq(dump(replay(read(ledger.path))), dump(db), "cut " .. cut)
	return status == "idle"
end

helpers.describe("Linux metrics ledger publication", function()
	if not Store.available then return end

	it("linux-ledger-publish: a regenerated file that is not whole on disk never replaces data.sql", function()
		local dir = Store.temp_dir()
		local db = dir .. "/metrics.sqlite"
		local store = new_store(db)
		insert_rows(db, 1, "2026-11-05")
		local ledger = make_ledger(dir, store)
		assert(ledger:prepare())
		run_to_idle(ledger)
		local before = read(ledger.path)
		assert(sqlite(db, "UPDATE events_typing SET text='enc:v1:cipher';"))
		for label, damage in pairs(DAMAGE) do
			local fs = Ledger.native_ports()
			damage(fs, Ledger.native_ports(), ledger.rebuild_path)
			local other = make_ledger(dir, store, nil, fs)
			assert(other:prepare())
			other:request_rebuild()
			local status
			for _ = 1, 50 do
				status = other:step()
				if status ~= "more" then break end
				require("luv").run("once")
			end
			helpers.assert_eq(status, "failed", label)
			helpers.assert_eq(read(ledger.path), before, label)
		end
	end)

	it("linux-ledger-publish: a stop after any step leaves a whole ledger, and the next start completes it", function()
		local steps = nil
		local Publication = require("metrics.engine.journal.ledger_publication")
		local whole_slice = Publication.VERIFY_BYTES_PER_STEP
		Publication.VERIFY_BYTES_PER_STEP = 1000
		for cut = 1, 60 do
			if stop_after(cut) then steps = cut break end
		end
		Publication.VERIFY_BYTES_PER_STEP = whole_slice
		helpers.assert_true(steps ~= nil and steps > 6, "the publication is cut into steps")
	end)
end)
