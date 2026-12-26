--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_flush_receipts.lua

--- ==============================================================================
--- MODULE: A Flush Whose Answers Go Missing
--- DESCRIPTION:
--- The flush's state machine against a stand-in worker that answers, loses or
--- garbles each script on request: a committed batch is never sent again, an
--- unknown outcome is looked up instead of guessed, and a stop never claims
--- more than what was acknowledged.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE
local NAME = "core.fs.engine.sqlite_batch_process"
local DAY = "2026-10-15"

local RESERVED = { ok = true, output = "5\n" }
local COMMITTED = { ok = true, output = "1\n" }
local ABSENT = { ok = true, output = "0\n" }
local PRESENT = { ok = true, output = "1\n" }
local LOST = { ok = false, output = "" }

--- What a script sent to the worker is for.
local function kind_of(body)
	if body:find("linux_next_event_id", 1, true) then return "reservation" end
	if body:find("SELECT COUNT(*) FROM meta", 1, true) then return "resolve" end
	if body:find("DELETE FROM meta WHERE key='linux_flush_commit:", 1, true) then return "cleanup" end
	return "commit"
end

--- Runs the body with a worker whose every script is recorded and answered by
--- hand: `worker.answer(receipt)` settles the one in flight.
local function with_worker(body)
	local previous = package.loaded[NAME]
	local worker = { sent = {}, cancelled = 0, available = true, start_fails = {} }
	package.loaded[NAME] = {
		is_available = function() return worker.available end,
		close = function() return true end,
		start = function(path, script)
			local kind = kind_of(script)
			worker.sent[#worker.sent + 1] = { path = path, script = script, kind = kind }
			local fault = worker.start_fails[kind]
			if fault == "raises" then error("cannot start") end
			if fault == "refuses" then return nil end
			local child = {}
			function child:poll() local answer = worker.pending; worker.pending = nil; return answer end
			function child:cancel() worker.cancelled = worker.cancelled + 1 end
			return child
		end,
	}
	local ok, reason = xpcall(function()
		Store.with({ mode = "process" }, function(writer, db) body(worker, writer, db) end)
	end, debug.traceback)
	package.loaded[NAME] = previous
	if not ok then error(reason, 0) end
end

local function payload()
	return { raw = { typing = { { ts = DAY .. " 10:00:00.000", date = DAY, app = "a", text = "t" } },
		hotstrings = {}, shortcuts = {}, switches = {} }, upserts = {} }
end

local function step(worker, operation, receipt)
	worker.pending = receipt
	return operation:pump()
end

local function kinds(worker)
	local out = {}
	for index, sent in ipairs(worker.sent) do out[index] = sent.kind end
	return out
end

--- Starts a flush and takes it to the commit in flight.
local function committing(worker, writer)
	local operation = assert(writer.start_flush(DEVICE, payload()))
	step(worker, operation, RESERVED)
	helpers.assert_eq(operation:phase(), "commit")
	return operation
end

helpers.describe("metrics writer: a flush the worker answers", function()
	helpers.it("reserves, commits once, retires its marker and only then settles", function()
		with_worker(function(worker, writer, db)
			local operation = assert(writer.start_flush(DEVICE, payload()))
			helpers.assert_eq(operation:phase(), "reservation")
			helpers.assert_eq(operation:has_native_operation(), true)
			helpers.assert_eq(operation:is_retryable(), false)
			helpers.assert_eq(operation:is_read_safe(), false)
			helpers.assert_eq(operation:pump(), false, "no answer yet")
			helpers.assert_eq(operation:phase(), "reservation")
			helpers.assert_eq(step(worker, operation, RESERVED), false)
			local commit = worker.sent[2].script
			helpers.assert_true(commit:find("'linux_flush_commit:5:1','committed'", 1, true) ~= nil, "no unique marker")
			-- The script itself, run by the real CLI, stores the batch and answers 1.
			helpers.assert_eq(Store.sql(db, commit), "1\n")
			helpers.assert_eq(Store.value(db, "SELECT id FROM events_typing;"), "5")
			helpers.assert_eq(step(worker, operation, COMMITTED), false)
			helpers.assert_eq(operation:phase(), "cleanup")
			helpers.assert_eq(operation:is_read_safe(), false)
			Store.sql(db, worker.sent[3].script)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE key LIKE 'linux_flush_commit:%';"), "0")
			helpers.assert_eq(step(worker, operation, COMMITTED), true)
			helpers.assert_eq(operation.result, { committed = true })
			helpers.assert_eq(operation:is_read_safe(), true)
			helpers.assert_eq(kinds(worker), { "reservation", "commit", "cleanup" })
			helpers.assert_eq(worker.sent[1].path, db)
			helpers.assert_eq(operation:pump(), true)
			helpers.assert_eq(#worker.sent, 3)
		end)
	end)

	helpers.it("settles as committed even when the marker cannot be retired", function()
		with_worker(function(worker, writer)
			local operation = committing(worker, writer)
			step(worker, operation, COMMITTED)
			helpers.assert_eq(step(worker, operation, LOST), true)
			helpers.assert_eq(operation.result, { committed = true })
		end)
	end)

	helpers.it("settles as committed when the marker's removal cannot even start", function()
		with_worker(function(worker, writer)
			local operation = committing(worker, writer)
			worker.start_fails.cleanup = "refuses"
			helpers.assert_eq(step(worker, operation, COMMITTED), true)
			helpers.assert_eq(operation.result, { committed = true })
		end)
	end)

end)

helpers.describe("metrics writer: a reservation and the ids it hands out", function()
	helpers.it("takes a reservation answer it cannot read for none", function()
		for _, receipt in ipairs({ LOST, { ok = false, output = "5\n" }, { ok = true, output = "" },
			{ ok = true, output = "05\n" }, { ok = true, output = "5\n6\n" }, { ok = true, output = "5.5\n" },
			{ ok = true, output = "9007199254740991\n" }, { ok = true } }) do
			with_worker(function(worker, writer)
				local operation = assert(writer.start_flush(DEVICE, payload()))
				helpers.assert_eq(step(worker, operation, receipt), false)
				helpers.assert_eq(operation:phase(), "reservation_retry", tostring(receipt.output))
				helpers.assert_eq(operation:is_read_safe(), true)
				helpers.assert_eq(operation:retry(), true)
				step(worker, operation, RESERVED)
				helpers.assert_eq(operation:phase(), "commit")
				helpers.assert_eq(kinds(worker), { "reservation", "reservation", "commit" })
			end)
		end
	end)

	helpers.it("accepts the last id that still fits", function()
		with_worker(function(worker, writer)
			local operation = assert(writer.start_flush(DEVICE, payload()))
			step(worker, operation, { ok = true, output = "9007199254740990\n" })
			helpers.assert_eq(operation:phase(), "commit")
		end)
	end)

	helpers.it("takes one id even for a flush that holds no row", function()
		Store.with({}, function(writer, db)
			if not writer.flush_transport_available() then return end
			local empty = payload()
			empty.raw.typing = {}
			local operation = assert(writer.start_flush(DEVICE, empty))
			local uv = require("luv")
			while not operation:is_settled() do
				uv.run("nowait")
				operation:pump()
				uv.sleep(1)
			end
			helpers.assert_eq(Store.value(db, "SELECT value FROM meta WHERE key='linux_next_event_id';"), "2",
				"two flushes would share one commit marker")
		end)
	end)
end)

helpers.describe("metrics writer: a commit whose answer is lost", function()
	helpers.it("looks the marker up and does not send the batch again when it is there", function()
		for _, receipt in ipairs({ LOST, { ok = false, output = "1\n" }, { ok = true, output = "" } }) do
			with_worker(function(worker, writer)
				local operation = committing(worker, writer)
				step(worker, operation, receipt)
				helpers.assert_eq(operation:phase(), "resolve")
				helpers.assert_true(worker.sent[3].script:find("'linux_flush_commit:5:1'", 1, true) ~= nil)
				step(worker, operation, PRESENT)
				helpers.assert_eq(operation:phase(), "cleanup")
				step(worker, operation, COMMITTED)
				helpers.assert_eq(operation.result, { committed = true })
				helpers.assert_eq(kinds(worker), { "reservation", "commit", "resolve", "cleanup" })
			end)
		end
	end)

	helpers.it("sends the very same batch again once the marker is known absent", function()
		with_worker(function(worker, writer)
			local operation = committing(worker, writer)
			step(worker, operation, LOST)
			helpers.assert_eq(step(worker, operation, ABSENT), false)
			helpers.assert_eq(operation:phase(), "commit_retry")
			helpers.assert_eq(operation:retry(), true)
			helpers.assert_eq(worker.sent[4].script, worker.sent[2].script)
			step(worker, operation, COMMITTED)
			step(worker, operation, COMMITTED)
			helpers.assert_eq(operation.result, { committed = true })
		end)
	end)

	helpers.it("asks again while the lookup itself has no answer", function()
		for _, receipt in ipairs({ LOST, { ok = false, output = "0\n" }, { ok = true, output = "2\n" } }) do
			with_worker(function(worker, writer)
				local operation = committing(worker, writer)
				step(worker, operation, LOST)
				step(worker, operation, receipt)
				helpers.assert_eq(operation:phase(), "resolve_retry")
				helpers.assert_eq(operation:is_read_safe(), false, "nothing says whether the batch landed")
				helpers.assert_eq(operation:retry(), true)
				helpers.assert_eq(operation:phase(), "resolve")
				step(worker, operation, PRESENT)
				helpers.assert_eq(operation:phase(), "cleanup")
			end)
		end
	end)
end)

--- The flush must end uncommitted, saying why.
local function assert_abandoned(operation, reason)
	helpers.assert_eq(operation:is_settled(), true)
	helpers.assert_eq(operation.result.committed, false)
	helpers.assert_contains(operation.result.error, reason)
end

helpers.describe("metrics writer: a flush stopped on the way", function()
	helpers.it("cancels the worker and waits for it before settling", function()
		with_worker(function(worker, writer)
			local operation = assert(writer.start_flush(DEVICE, payload()))
			helpers.assert_eq(operation:cancel(), false)
			helpers.assert_eq(worker.cancelled, 1)
			helpers.assert_eq(operation:has_native_operation(), true)
			helpers.assert_eq(operation:retry(), false)
			helpers.assert_eq(step(worker, operation, LOST), true)
			assert_abandoned(operation, "reservation was not acknowledged")
			helpers.assert_eq(operation:cancel(), true)
			helpers.assert_eq(worker.cancelled, 1)
		end)
	end)

	helpers.it("sends no batch after a reservation that came back too late", function()
		with_worker(function(worker, writer)
			local operation = assert(writer.start_flush(DEVICE, payload()))
			operation:cancel()
			helpers.assert_eq(step(worker, operation, RESERVED), true)
			assert_abandoned(operation, "stopped before its data transaction")
			helpers.assert_eq(kinds(worker), { "reservation" })
		end)
	end)

	helpers.it("says a batch it cannot compose was refused", function()
		with_worker(function(worker, writer)
			local bad = payload()
			bad.upserts = { { kind = "system_day", args = { {} } } }
			local operation = assert(writer.start_flush(DEVICE, bad))
			operation:cancel()
			helpers.assert_eq(step(worker, operation, RESERVED), true)
			assert_abandoned(operation, "composition was refused")
		end)
	end)

	helpers.it("still looks up a commit that was in flight, and reports it", function()
		with_worker(function(worker, writer)
			local operation = committing(worker, writer)
			operation:cancel()
			step(worker, operation, LOST)
			step(worker, operation, PRESENT)
			step(worker, operation, COMMITTED)
			helpers.assert_eq(operation.result, { committed = true })
		end)
	end)

	helpers.it("reports a rolled-back batch once the lookup says so", function()
		with_worker(function(worker, writer)
			local operation = committing(worker, writer)
			operation:cancel()
			step(worker, operation, LOST)
			helpers.assert_eq(step(worker, operation, ABSENT), true)
			assert_abandoned(operation, "rolled back before shutdown")
			helpers.assert_eq(operation:is_read_safe(), true)
		end)
	end)

	helpers.it("admits it does not know when even the lookup is lost", function()
		with_worker(function(worker, writer)
			local operation = committing(worker, writer)
			operation:cancel()
			step(worker, operation, LOST)
			helpers.assert_eq(step(worker, operation, LOST), true)
			assert_abandoned(operation, "outcome remains unknown")
			helpers.assert_eq(operation:is_read_safe(), false)
		end)
	end)

end)

helpers.describe("metrics writer: a flush the worker would not take", function()
	helpers.it("keeps a committed batch committed when stopped while retiring its marker", function()
		with_worker(function(worker, writer)
			local operation = committing(worker, writer)
			step(worker, operation, COMMITTED)
			operation:cancel()
			helpers.assert_eq(step(worker, operation, LOST), true)
			helpers.assert_eq(operation.result, { committed = true })
		end)
	end)

	for _, kind in ipairs({ "commit", "resolve" }) do
		helpers.it("gives up a " .. kind .. " the worker would not take, without a receipt", function()
			with_worker(function(worker, writer)
				worker.start_fails[kind] = "refuses"
				local operation = assert(writer.start_flush(DEVICE, payload()))
				step(worker, operation, RESERVED)
				if kind == "resolve" then step(worker, operation, LOST) end
				helpers.assert_eq(operation:phase(), kind .. "_retry")
				helpers.assert_eq(operation:is_retryable(), true)
				helpers.assert_eq(operation:pump(), false)
				operation:cancel()
				helpers.assert_eq(operation:pump(), true)
				assert_abandoned(operation, "without a conclusive commit receipt")
			end)
		end)
	end

	helpers.it("stays unsettled for good when starting the worker raised", function()
		with_worker(function(worker, writer)
			worker.start_fails.commit = "raises"
			local operation = assert(writer.start_flush(DEVICE, payload()))
			step(worker, operation, RESERVED)
			helpers.assert_eq(operation:phase(), "uncertain")
			helpers.assert_eq(operation:is_retryable(), false)
			helpers.assert_eq(operation:is_read_safe(), false)
			helpers.assert_eq(operation:cancel(), false)
			helpers.assert_eq(operation:pump(), false, "a process that may exist cannot be declared over")
			helpers.assert_eq(writer.close_db(), false)
		end)
	end)

	helpers.it("retries a reservation the worker would not take", function()
		with_worker(function(worker, writer)
			worker.start_fails.reservation = "refuses"
			local operation = assert(writer.start_flush(DEVICE, payload()))
			helpers.assert_eq(operation:phase(), "reservation_retry")
			helpers.assert_eq(operation:has_native_operation(), false)
			worker.start_fails.reservation = nil
			helpers.assert_eq(operation:retry(), true)
			helpers.assert_eq(operation:phase(), "reservation")
		end)
	end)

	helpers.it("refuses a list with a hole, which would be committed without its later rows", function()
		with_worker(function(worker, writer)
			local row = payload().raw.typing[1]
			local holed = payload()
			holed.raw.typing = { [1] = row, [2] = row, [4] = row }
			helpers.assert_throws(function() writer.start_flush(DEVICE, holed) end)
			helpers.assert_eq(#worker.sent, 0)
		end)
	end)
end)
