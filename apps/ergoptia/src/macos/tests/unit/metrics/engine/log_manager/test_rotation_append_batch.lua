--- tests/unit/metrics/engine/log_manager/test_rotation_append_batch.lua

--- ==============================================================================
--- MODULE: Journal Batch Append
--- DESCRIPTION:
--- The deferred drain hands today.log every row accepted in its window at once.
--- These cases pin that a batch is one write, that a refused batch keeps its
--- exact receipt (same rows, same order) for the retry, and that no other batch
--- can overtake it (journal-coalesce).
---
--- ROOT CAUSE ENCODED:
--- Every keystroke row was its own unbuffered write. With the configuration
--- folder on a network share each write is a round trip on the thread that
--- serves the event taps.
--- ==============================================================================

local helpers = require("tests.helpers")

local TODAY = "/tmp/ergopti_rotation_batch_today.log"

--- Runs a body over a fresh rotation whose today.log is an in-memory handle.
--- @param body function(rotation, journal) journal = { writes, bytes(), fail_next }.
local function with_rotation(body)
	helpers.with_stub_scope({
		"metrics.engine.journal.rotation", "core.fs.adapters.ledger_append", "core.logger.engine.logger",
		"metrics.engine.journal.timestamp", "core.events.timer_scheduler", "diagnostics.engine.reports.error_description",
		"core.text.engine.number_policy",
	}, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		local rotation = helpers.load_with_stubs("metrics.engine.journal.rotation")
		local journal = { writes = 0, fail_next = false }
		local bytes = ""
		journal.bytes = function() return bytes end
		local ByteCursor = require("tests.support.keystats.byte_stream_cursor")
		local real_open = io.open
		local outcome = table.pack(xpcall(function()
			io.open = function(path, mode)
				helpers.assert_eq(path, TODAY)
				helpers.assert_eq(mode, "a+")
				local handle = {}
				function handle:setvbuf(value) return value == "no" end
				function handle:write(text)
					journal.writes = journal.writes + 1
					if journal.fail_next then journal.fail_next = false; return nil, "controlled refusal", 5 end
					bytes = bytes .. text
					return self
				end
				function handle:close() return true end
				ByteCursor.attach(handle, function() return bytes end)
				return handle
			end
			rotation.init({ recovery_turn_bytes = 65536, paths = { today_log_path = TODAY }, state = {},
				today_log_date = "2024-06-01" })
			body(rotation, journal)
		end, debug.traceback))
		io.open = real_open
		if not outcome[1] then error(outcome[2], 0) end
	end)
end

--- One keystroke row.
--- @param n integer
--- @return table entry
local function row(n)
	return { type = "system_event", action = "physical_press", timestamp = "2024-06-01 12:00:00.000", n = n }
end

helpers.describe("journal batch append (journal-coalesce)", function()
	helpers.it("writes a batch of rows in one write, in order", function()
		with_rotation(function(rotation, journal)
			local batch = {}
			for n = 1, 10 do batch[n] = row(n) end
			helpers.assert_eq(rotation.append_batch(batch), true)
			helpers.assert_eq(journal.writes, 1, "ten rows, one write")
			local seen = {}
			for line in journal.bytes():gmatch("[^\n]+") do seen[#seen + 1] = hs.json.decode(line).n end
			helpers.assert_eq(#seen, 10, "every row is one journal line")
			helpers.assert_eq(table.concat(seen, ","), "1,2,3,4,5,6,7,8,9,10")
		end)
	end)

	helpers.it("keeps a refused batch's exact receipt and refuses any other batch", function()
		with_rotation(function(rotation, journal)
			local batch = { row(1), row(2) }
			journal.fail_next = true
			helpers.assert_eq(rotation.append_batch(batch), false, "a refused write is not acknowledged")
			helpers.assert_true(rawequal(rotation.pending_entries()[2], batch[2]), "every row of the batch is owned")
			helpers.assert_eq(#rotation.pending_entries(), 2)
			helpers.assert_eq(rotation.append_batch({ batch[1] }), false, "a different batch cannot overtake")
			helpers.assert_eq(rotation.append_batch({ batch[1], batch[2], row(3) }), false)
			helpers.assert_eq(rotation.append_batch(batch), true, "the exact batch settles on retry")
			helpers.assert_eq(rotation.pending_entries(), nil)
			local count = select(2, journal.bytes():gsub("\n", ""))
			helpers.assert_eq(count, 2, "each row is written once")
		end)
	end)

	helpers.it("keeps append_log as a batch of one", function()
		with_rotation(function(rotation, journal)
			helpers.assert_eq(rotation.append_log(row(1)), true)
			helpers.assert_eq(rotation.append_log({}), false, "a row without a type is refused")
			helpers.assert_eq(rotation.append_batch({}), false, "an empty batch is refused")
			helpers.assert_eq(journal.writes, 1)
		end)
	end)
end)

return true
