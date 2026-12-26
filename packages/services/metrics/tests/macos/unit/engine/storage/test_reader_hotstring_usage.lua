--- tests/unit/metrics/engine/storage/test_reader_hotstring_usage.lua

--- ==============================================================================
--- MODULE: Hotstring Usage Read Tests (macOS)
--- DESCRIPTION:
--- The paged read behind the hotstring ranking: its filters, its pages, the
--- pause between them, and a refused page, over a scripted SQLite handle.
--- ==============================================================================

local helpers = require("tests.helpers")

local PAGE_ROWS = require("core.timing.engine.timings").count("keystats", "hotstring_usage_page_rows")

--- Runs one read over `total` stored rows; the page after `fail_after` is refused.
local function read(total, fail_after)
	local log = { sql = {}, opened = 0, closed = 0, pauses = 0 }
	local reader = helpers.load_with_stubs("metrics.engine.reader.sqlite_reader", {
		sqlite3 = { OPEN_READONLY = 1, open = function()
			log.opened = log.opened + 1
			return {
				exec = function() return 0 end,
				close = function() log.closed = log.closed + 1 end,
				nrows = function(_, sql)
					log.sql[#log.sql + 1] = sql
					local after = tonumber(sql:match("rowid>(%d+)"))
					if fail_after and after >= fail_after then error("refused") end
					local index, last = after, math.min(total, after + PAGE_ROWS)
					return function()
						if index >= last then return nil end
						index = index + 1
						return { position = index, trigger = "sealed:ok", h_type = "rolls", net_saved_chars = 1 }
					end
				end,
			}
		end },
	})
	local usage = reader.read_hotstring_usage("/db", { start_date = "2026-01-01", end_date = "2026-01-31", apps = { "L'app" } }, {
		decrypt = function(value) return (value:gsub("^sealed:", "")) end,
		vault_state = function() return "unlocked" end,
	}, { pause = function() log.pauses = log.pauses + 1 end })
	return usage, log
end

helpers.describe("sqlite_reader: hotstring usage", function()
	helpers.it("(hotstring-ranking) counts every page once and pauses with no handle open", function()
		local usage, log = read(2 * PAGE_ROWS + 1)
		helpers.assert_eq(usage, { rows = { { trigger = "ok", family = "rolls", uses = 2 * PAGE_ROWS + 1, saved_chars = 2 * PAGE_ROWS + 1 } },
			unreadable = 0, locked = false, incomplete = false })
		helpers.assert_eq(log.pauses, 2)
		helpers.assert_eq(log.opened, 3)
		helpers.assert_eq(log.closed, 3)
		helpers.assert_true(log.sql[1]:find("WHERE date >= '2026-01-01' AND date <= '2026-01-31' AND app IN ('L''app','Unknown') AND kind='fired'", 1, true) ~= nil,
			log.sql[1])
	end)

	helpers.it("(hotstring-ranking) a refused page keeps the counts read before it and says so", function()
		local usage = read(3 * PAGE_ROWS, PAGE_ROWS)
		helpers.assert_eq(usage.rows[1].uses, PAGE_ROWS)
		helpers.assert_eq(usage.incomplete, true)
	end)
end)
