--- tests/unit/metrics/engine/privacy/purge_ledger/test_purge_sources.lua

--- ==============================================================================
--- MODULE: Every File That Feeds data.sql Is Cleaned, Or The Purge Is Not Done
--- DESCRIPTION:
--- A purged line left in today.log, among the rows set aside or beside the ledger
--- comes back at the next ingest. Each file is cleaned even when another refuses,
--- and one refusal is enough for the purge to stay unfinished.
--- ==============================================================================

local helpers = require("tests.helpers")
local Zone = require("core.timing.host_zone")

local SLOTS = { "metrics.engine.journal.purge_sources", "core.fs.adapters.file_system",
	"core.fs.adapters.ledger_append", "core.fs.adapters.ledger_scrub" }
local PATHS = { today_log_path = "/m/today.log", data_sql_path = "/m/data.sql" }
local TODAY, ASIDE, BATCH = "/m/today.log", "/m/today.log.sealed", "/m/data.sql.batch"
local STAGES = { "/m/data.sql.migrating", "/m/data.sql.network-names" }

local PURGES = { { ts = "2026-12-26 11:00:00.000", utc = "2026-12-26 11:00:00.000", utc_offset_min = 0 } }
local OLD = '{"timestamp":"2020-03-04 10:00:00.000","text":"purged"}'
local NEW = '{"timestamp":"2099-01-02 10:00:00.000","text":"kept"}'
local LATEST = '{"timestamp":"2099-01-03 10:00:00.000","text":"kept too"}'

--- Runs a case over files in memory.
--- @param files table Content by path.
--- @param body function fn(disk, clean); disk = { files, changed, refused = { [path] = true } }
local function with_disk(files, body)
	helpers.with_fresh_modules(SLOTS, function()
		local disk = { files = files, changed = {}, refused = {} }
		--- @return boolean changed False, with the file untouched, where the case refuses it.
		local function change(path, content)
			if disk.refused[path] == true then return false end
			disk.changed[#disk.changed + 1], disk.files[path] = path, content
			return true
		end
		package.loaded["core.fs.adapters.file_system"] = {
			read_with_status = function(path)
				if disk.refused[path] == "read" then return files[path], "error" end
				if files[path] == nil then return nil, "absent" end
				return files[path], "ok"
			end,
			write = change,
		}
		package.loaded["core.fs.adapters.ledger_append"] = { retire = function(path) return change(path .. ".batch", nil) end }
		package.loaded["core.fs.adapters.ledger_scrub"] = {
			JOURNAL_SUFFIX = ".batch",
			exists = function(path) return files[path] ~= nil end,
			remove = function(path) return files[path] == nil or change(path, nil) end,
			blank = function(path, ranges)
				local content = files[path]
				for _, range in ipairs(ranges) do
					content = content:sub(1, range.at) .. string.rep(" ", range.length)
						.. content:sub(range.at + range.length + 1)
				end
				return change(path, content)
			end,
		}
		local Sources = require("metrics.engine.journal.purge_sources")
		body(disk, function() return Sources.clean(PATHS, PURGES, Zone) end)
	end)
end

--- Every source, each holding a purged row.
local function all_sources()
	return { [TODAY] = OLD .. "\n" .. NEW .. "\n", [ASIDE] = OLD .. "\n" .. NEW .. "\n" .. LATEST .. "\n",
		[BATCH] = OLD, [STAGES[1]] = OLD, [STAGES[2]] = OLD }
end

local CLEANED = { [TODAY] = string.rep(" ", #OLD) .. "\n" .. NEW .. "\n", [ASIDE] = NEW .. "\n" .. LATEST .. "\n" }

helpers.describe("the files data.sql is fed from, after a purge", function()
	helpers.it("keep only the later rows, today.log at its size", function()
		with_disk(all_sources(), function(disk, clean)
			helpers.assert_eq(clean(), true)
			helpers.assert_eq(disk.files, CLEANED)
		end)
	end)

	helpers.it("are left untouched once they are clean", function()
		with_disk(all_sources(), function(disk, clean)
			clean()
			disk.changed = {}
			helpers.assert_eq(clean(), true)
			helpers.assert_eq(disk.changed, {}, "files written although nothing was left to erase")
		end)
	end)

	helpers.it("need not exist", function()
		with_disk({}, function(disk, clean)
			helpers.assert_eq({ clean(), disk.files, disk.changed }, { true, {}, {} })
		end)
	end)

	helpers.it("give up every row set aside when all are purged", function()
		with_disk({ [ASIDE] = OLD .. "\n" .. OLD .. "\n" }, function(disk, clean)
			helpers.assert_eq({ clean(), disk.files }, { true, { [ASIDE] = "" } })
		end)
	end)
end)

helpers.describe("a purge one source refuses", function()
	for _, path in ipairs({ TODAY, ASIDE, BATCH, STAGES[1], STAGES[2] }) do
		helpers.it("is not done while " .. path .. " keeps its text, and cleans the others", function()
			with_disk(all_sources(), function(disk, clean)
				disk.refused[path] = true
				helpers.assert_eq(clean(), false)
				local expected = { [TODAY] = CLEANED[TODAY], [ASIDE] = CLEANED[ASIDE] }
				expected[path] = all_sources()[path]
				helpers.assert_eq(disk.files, expected)
				disk.refused = {}
				helpers.assert_eq({ clean(), disk.files }, { true, CLEANED }, "the next try ends the purge")
			end)
		end)
	end

	for _, path in ipairs({ TODAY, ASIDE }) do
		helpers.it("is not done while " .. path .. " cannot be read whole", function()
			for _, part in ipairs({ false, NEW:sub(1, 9) }) do
				with_disk({ [path] = part or nil }, function(disk, clean)
					disk.refused[path] = "read"
					helpers.assert_eq({ clean(), disk.changed }, { false, {} })
				end)
			end
		end)
	end
end)
