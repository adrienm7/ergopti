--- tests/unit/metrics/engine/journal/test_log_manager_unread_tail.lua

--- ==============================================================================
--- MODULE: Regression - a journal tail with no usable row must not stop rotation
--- DESCRIPTION:
--- A day whose last journal bytes hold no usable row (only rows set aside under
--- a closed vault, or a line torn by a crash) is read to its end. The rotation
--- owner retires today.log only when the consumed offset equals its size, so
--- those bytes must count as consumed; otherwise the rotation stays pending and
--- every later row is refused. No ingest follows an empty read.
--- ==============================================================================

local helpers = require("tests.helpers")

local SLOTS = { "metrics.engine.journal.rotation", "metrics.engine.journal.set_aside",
	"core.logger.engine.logger", "hs.fs", "hs.json", "hs.sqlite3", "hs.timer" }

local ROW = '{"type":"shortcut","timestamp":"2026-03-04 10:00:00.000","key":"k"}\n'

--- Reads a journal holding the given bytes.
--- @param bytes string
--- @param body function Receives the rotation and the file size.
local function with_journal(bytes, body)
	helpers.with_stub_scope(SLOTS, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		for _, name in ipairs({ "fs", "json", "sqlite3", "timer" }) do package.loaded["hs." .. name] = _G.hs[name] end
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		assert(file:write(bytes))
		assert(file:close())
		local rotation = require("metrics.engine.journal.rotation")
		rotation.init({ paths = { today_log_path = path }, state = {}, recovery_turn_bytes = 65536 })
		local ok, failure = xpcall(body, debug.traceback, rotation, #bytes)
		os.remove(path)
		if not ok then error(failure, 0) end
	end)
end

helpers.describe("a journal tail without usable rows", function()
	helpers.it("counts the torn bytes it read as consumed", function()
		with_journal('{"type":"shortc', function(rotation, size)
			local rows, _, status = rotation.read_new_entries()
			helpers.assert_eq(#rows, 0)
			helpers.assert_eq(status, rotation.READ_STATUS_EOF)
			helpers.assert_eq(rotation.get_offset(), size)
		end)
	end)

	helpers.it("leaves usable rows unconsumed until their ingest commits", function()
		with_journal(ROW, function(rotation, size)
			local rows, new_offset = rotation.read_new_entries()
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(new_offset, size)
			helpers.assert_eq(rotation.get_offset(), 0)
		end)
	end)
end)
