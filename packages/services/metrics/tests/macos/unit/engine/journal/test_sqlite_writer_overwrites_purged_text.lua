--- tests/unit/metrics/engine/journal/test_sqlite_writer_overwrites_purged_text.lua

--- ==============================================================================
--- MODULE: A Cache That Cannot Overwrite What It Deletes
--- DESCRIPTION:
--- A purge deletes rows through the writer's connection. A cache that would only
--- mark their pages free, and keep the purged words readable in its file, is not
--- opened, and the log names what SQLite refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Writer = require("tests.support.metrics.writer_fixture")

helpers.describe("a cache that refuses to overwrite deleted text", function()
	helpers.it("is not opened, and the log says so", function()
		Writer.run({ refuse = { "PRAGMA secure_delete" } }, function(writer, world)
			helpers.assert_eq(writer.open_db(), false)
			helpers.assert_nil(writer.get_db())
			local errors = Writer.lines(world, "error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find("overwriting deleted text failed: refused", 1, true) ~= nil, errors[1])
		end)
	end)
end)
