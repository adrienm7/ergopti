--- tests/unit/metrics/engine/journal/test_sqlite_writer_two_caches.lua

--- ==============================================================================
--- MODULE: Letting A Refused Cache Go While Another One Is Open
--- DESCRIPTION:
--- The line that says a refused cache could not be closed can make the metrics open
--- it again. Closing the refused handle later must not make the writer forget the
--- cache it writes to: its rows would be lost and its handle never closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Writer = require("tests.support.metrics.writer_fixture")

helpers.describe("a cache opened from the line that keeps a refused one", function()
	for name, close_again in pairs({
		["is closed"] = function(db) db.open = false; return 0 end,
		["is lost"] = function(db) db.open = false; error("the handle is gone", 0) end,
	}) do
		helpers.it("stays the writer's own when the refused one " .. name, function()
			local handles = {}
			Writer.run({ refuse = { "PRAGMA journal_mode" }, configure = function(db)
				handles[#handles + 1] = db
				if #handles > 1 then return end
				local closes = 0
				db.close = function(self)
					closes = closes + 1
					if closes == 1 then return 5 end
					return close_again(self)
				end
			end }, function(writer, world)
				local logger, reopened = package.loaded["core.logger.engine.logger"], nil
				local report = logger.error
				logger.error = function(...)
					report(...)
					local last = world.logs[#world.logs].text
					if reopened == nil and last:find("open handle retained", 1, true) then
						world.refuse = {}
						reopened = writer.open_db()
					end
				end
				helpers.assert_eq({ writer.open_db(), reopened }, { false, true })
				helpers.assert_true(writer.get_db() == handles[2])
				helpers.assert_eq(writer.close_db(), false)
				helpers.assert_true(writer.get_db() == handles[2], "the open cache was forgotten")
				helpers.assert_eq(handles[2].open, true)
			end)
		end)
	end
end)
