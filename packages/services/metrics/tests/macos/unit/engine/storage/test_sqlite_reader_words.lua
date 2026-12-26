--- tests/unit/metrics/engine/storage/test_sqlite_reader_words.lua

--- What the completions read of the statistics: one short read on a handle that
--- is always closed, and no answer rather than half of one.
local helpers = require("tests.helpers")

helpers.describe("keystats words of the completions (macOS)", function()
	--- The reader over a store that answers `rows`, or raises.
	local function reader_over(rows)
		local seen = { closed = 0 }
		local sqlite3 = require("hs.sqlite3")
		local before = sqlite3.open
		sqlite3.open = function(path, flags)
			seen.path, seen.flags = path, flags
			if rows == nil then return nil, "no store" end
			return {
				exec = function() return 0 end,
				nrows = function(_, sql)
					seen.sql = sql
					if rows == "broken" then error("no such table") end
					local index = 0
					return function()
						index = index + 1
						return rows[index]
					end
				end,
				close = function() seen.closed = seen.closed + 1 end,
			}
		end
		package.loaded["metrics.engine.reader.sqlite_reader"], package.loaded["metrics.engine.reader.word_reader"] = nil, nil
		local reader = require("metrics.engine.reader.word_reader")
		return reader, seen, function() sqlite3.open = before end
	end

	helpers.it("reads the days and the words of one day", function()
		local reader, seen, restore = reader_over({ { date = "2026-01-02" }, { date = "2026-01-01" } })
		local days = reader.days("/m/db.sqlite", "2026-01-01")
		restore()
		helpers.assert_eq(table.concat(days, " "), "2026-01-02 2026-01-01")
		helpers.assert_contains(seen.sql, "date >= '2026-01-01'")
		helpers.assert_eq(seen.closed, 1)
		reader, seen, restore = reader_over({ { token = "Zorblax", c = 5.0 } })
		local words = reader.of_day("/m/db.sqlite", "2026-01-02")
		restore()
		helpers.assert_eq(words[1][1] .. " " .. words[1][2] * 2, "Zorblax " .. 5.0 * 2)
		helpers.assert_contains(seen.sql, "date = '2026-01-02'")
	end)

	helpers.it("answers nothing when the store is absent or damaged, and closes it", function()
		local reader, _, restore = reader_over(nil)
		helpers.assert_nil(reader.days("/m/db.sqlite", "2026-01-01"))
		restore()
		local seen
		reader, seen, restore = reader_over("broken")
		helpers.assert_nil(reader.of_day("/m/db.sqlite", "2026-01-01"))
		restore()
		helpers.assert_eq(seen.closed, 1)
	end)
end)
