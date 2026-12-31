--- tests/unit/diagnostics/adapters/test_foreign_ledger_snapshot_behaviour.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Snapshot Behaviour (macOS)
--- DESCRIPTION:
--- Complements core/fs/adapters/storage/test_foreign_ledger_snapshot.lua with
--- the SQL framing rules, the open and close refusals, and the paced job that
--- start and poll own.
--- ==============================================================================

local helpers = require("tests.helpers")
local ContentDigest = require("tests.support.content_digest")

local TARGET = "diagnostics.adapters.foreign_ledger_snapshot"
local BATCH = "a\nCOMMIT;\n"

--- Loads the reader over a modelled file, hash and paced job.
--- @param options table { bytes, open_fails, seek_result, close_result, close_raises, closed_file }.
--- @param body function fn(adapter, world, digest).
local function with_reader(options, body)
	local world = { bytes = options.bytes or "", reads = {}, closes = 0, hashes = 0, jobs = {}, cancels = 0,
		cancel_result = true, options = options }
	local digest = ContentDigest.create()
	helpers.with_stub_scope({ TARGET, "core.timing.engine.paced_job" }, function()
		_G.hs = { hash = { new = function(algorithm)
			world.hashes = world.hashes + 1
			if world.options.no_hash then return nil end
			return digest.new(algorithm)
		end } }
		package.loaded["core.timing.engine.paced_job"] = { start = function(spec)
			if world.options.job_refused == "raise" then error("no runloop") end
			if world.options.job_refused then return nil end
			local job = { spec = spec, cancel = function()
				world.cancels = world.cancels + 1
				if world.cancel_result == "raise" then error("busy") end
				return world.cancel_result
			end }
			world.jobs[#world.jobs + 1] = job
			return job
		end }
		local adapter = require(TARGET)
		local original_open, original_type = io.open, io.type
		io.open = function(path, mode)
			if path ~= "/ledger" then return original_open(path, mode) end
			if world.options.open_fails then return nil, "denied" end
			local position = 0
			return {
				seek = function(_, _, offset)
					if world.options.seek_result ~= nil then return world.options.seek_result end
					position = offset
					return offset
				end,
				read = function(_, count)
					world.reads[#world.reads + 1] = count
					local result = world.bytes:sub(position + 1, position + count)
					position = position + #result
					return result
				end,
				close = function()
					world.closes = world.closes + 1
					if world.options.close_raises then error("close") end
					if world.options.close_result ~= nil then return world.options.close_result end
					return true
				end,
			}
		end
		if options.closed_file then io.type = function() return "closed file" end end
		local ok, err = xpcall(function() body(adapter, world, digest) end, debug.traceback)
		io.open, io.type = original_open, original_type
		if not ok then error(err, 0) end
	end)
end

--- Opens the modelled ledger.
local function open(adapter, world, offset, digest)
	return adapter.open("/ledger", #world.bytes, offset or 0, digest)
end

--- Verifies the whole modelled source in as few turns as the budget allows.
local function verify(bytes, offset, expected_prefix)
	local status, receipt, sha, reads
	with_reader({ bytes = bytes }, function(adapter, world, digest)
		local reader = open(adapter, world, offset, expected_prefix and digest.for_bytes(expected_prefix))
		status, receipt = adapter.advance(reader)
		if status == "ready" and receipt.digest then sha = digest.for_bytes(bytes:sub(1, receipt.applied_to)) end
		reads = world.reads
		helpers.assert_eq(world.closes, 1)
	end)
	return status, receipt, sha, reads
end

helpers.describe("foreign ledger snapshot: SQL framing", function()
	helpers.it("commits only up to the last whole COMMIT line and reads no further in the hash pass", function()
		local status, receipt, sha, reads = verify(BATCH .. "torn\nCOMMIT;")
		helpers.assert_eq(status, "ready")
		helpers.assert_eq(receipt, { chunk = BATCH, offset = 0, digest = sha, applied_to = #BATCH, cut = true })
		helpers.assert_eq(reads, { #BATCH + 12, #BATCH })
	end)

	for _, case in ipairs({
		{ "a COMMIT with no line before it", "COMMIT;\n" },
		{ "a COMMIT without its newline", "a\nCOMMIT;" },
		{ "an indented COMMIT", "a\n COMMIT;\n" },
		{ "a COMMIT inside a string", "'\nCOMMIT;\n" },
		{ "a string opened after a comment", "-- x\n'\nCOMMIT;\n" },
		{ "a string opened after a single dash", "- '\nCOMMIT;\n" },
		{ "an empty source", "" },
	}) do
		helpers.it("reports no committed image for " .. case[1], function()
			with_reader({ bytes = case[2] }, function(adapter, world)
				local status, receipt = adapter.advance(open(adapter, world))
				helpers.assert_eq(status, "ready")
				helpers.assert_eq(receipt, { chunk = "", uncommitted = true })
				helpers.assert_eq(world.closes, 1)
			end)
		end)
	end

	helpers.it("ignores a quote inside a comment", function()
		local bytes = "-- it's\nx\nCOMMIT;\n"
		local _, receipt = verify(bytes)
		helpers.assert_eq(receipt.applied_to, #bytes)
	end)

	helpers.it("closes a string after its last quote", function()
		local bytes = "'a'''\nCOMMIT;\n"
		local _, receipt = verify(bytes)
		helpers.assert_eq(receipt.applied_to, #bytes)
	end)

	helpers.it("imports nothing when the proved prefix already ends the committed image", function()
		local status, receipt = verify(BATCH .. "tail", #BATCH, BATCH)
		helpers.assert_eq(status, "ready")
		helpers.assert_eq(receipt, { chunk = "", uncommitted = false })
	end)

	helpers.it("replays from the start when the prefix digest differs", function()
		local _, receipt = verify(BATCH .. BATCH, #BATCH, "b\nCOMMIT;\n")
		helpers.assert_eq(receipt.offset, 0)
		helpers.assert_eq(receipt.chunk, BATCH .. BATCH)
	end)

	helpers.it("trusts a prefix that ends exactly at the captured size, not beyond", function()
		for _, case in ipairs({ { #BATCH, 1 }, { #BATCH + 1, 0 }, { 0, 0 } }) do
			with_reader({ bytes = BATCH }, function(adapter, world, digest)
				open(adapter, world, case[1], digest.for_bytes(BATCH))
				helpers.assert_eq(world.hashes, case[2], "offset " .. case[1])
			end)
		end
	end)
end)

helpers.describe("foreign ledger snapshot: turns and close", function()
	helpers.it("refuses a source whose framing moved between the passes", function()
		with_reader({ bytes = "a\nCOMMIT;\n" }, function(adapter, world)
			local reader = open(adapter, world)
			adapter.BYTES_PER_TURN = #world.bytes
			helpers.assert_eq(adapter.advance(reader), "pending")
			world.bytes = "abCOMMIT;\n"
			local status, stage = adapter.advance(reader)
			helpers.assert_eq(status, "failed")
			helpers.assert_eq(stage, "framing")
			helpers.assert_eq(world.closes, 1)
		end)
	end)

	helpers.it("scans at most 64 KiB in one step", function()
		with_reader({ bytes = ("x"):rep(70000) }, function(adapter, world)
			helpers.assert_eq(adapter.BYTES_PER_TURN, 65536)
			local reader = open(adapter, world)
			helpers.assert_eq(adapter.advance(reader), "pending")
			helpers.assert_eq(world.reads, { 65536 })
		end)
	end)

	helpers.it("fails the close stage without closing the stream twice", function()
		for _, bytes in ipairs({ "", BATCH }) do
			with_reader({ bytes = bytes, close_result = false }, function(adapter, world)
				local status, stage = adapter.advance(open(adapter, world))
				helpers.assert_eq(status, "failed")
				helpers.assert_eq(stage, "close")
				helpers.assert_eq(world.closes, 1)
			end)
		end
	end)
end)

helpers.describe("foreign ledger snapshot: open refusals", function()
	helpers.it("refuses a malformed size as state", function()
		with_reader({}, function(adapter)
			for _, size in ipairs({ -1, 0.5, math.huge, "4", 0 / 0 }) do
				local reader, stage = adapter.open("/ledger", size, 0, nil)
				helpers.assert_nil(reader)
				helpers.assert_eq(stage, "state")
			end
			local reader, stage = adapter.open("/ledger", 0, 0, ("A"):rep(64))
			helpers.assert_nil(reader, "a digest is lower-case")
			helpers.assert_eq(stage, "state")
		end)
	end)

	helpers.it("names the stage that refused and keeps no settled stream", function()
		local hex = ("a"):rep(64)
		for _, case in ipairs({
			{ options = { open_fails = true }, stage = "open", closes = 0 },
			{ options = { bytes = BATCH, seek_result = 3 }, stage = "seek", closes = 1 },
			{ options = { bytes = BATCH, no_hash = true }, stage = "hash", closes = 1 },
		}) do
			with_reader(case.options, function(adapter, world)
				local reader, stage = open(adapter, world, 2, hex)
				helpers.assert_nil(reader)
				helpers.assert_eq(stage, case.stage)
				helpers.assert_eq(world.closes, case.closes)
			end)
		end
	end)

	helpers.it("hands back the reader that still owns an unclosable stream", function()
		for _, options in ipairs({ { seek_result = 3, close_result = false }, { seek_result = 3, close_raises = true } }) do
			with_reader(options, function(adapter, world)
				local reader, stage = open(adapter, world)
				helpers.assert_eq(stage, "seek")
				helpers.assert_not_nil(reader.handle)
				helpers.assert_eq(adapter.close(reader), false)
				world.options.close_result, world.options.close_raises = true, nil
				helpers.assert_eq(adapter.close(reader), true)
				helpers.assert_nil(reader.handle)
			end)
		end
	end)

	helpers.it("settles a stream Lua already marked closed but refuses its read", function()
		with_reader({ bytes = "", close_result = false, closed_file = true }, function(adapter, world)
			local reader = open(adapter, world)
			local status, stage = adapter.advance(reader)
			helpers.assert_eq(status, "failed")
			helpers.assert_eq(stage, "close")
			helpers.assert_nil(reader.handle)
			helpers.assert_eq(adapter.close(reader), true)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 1/ Paced Job ===========
-- ================================
-- ================================

--- Starts a reader over the given source.
--- @param body function fn(adapter, reader, world, job).
local function started(options, body)
	with_reader(options, function(adapter, world)
		local reader = open(adapter, world)
		helpers.assert_eq(adapter.start(reader), true)
		body(adapter, reader, world, world.jobs[1])
	end)
end

helpers.describe("foreign ledger snapshot: paced verification", function()
	helpers.it("runs the job to its receipt, pausing between steps, and publishes only when polled", function()
		started({ bytes = BATCH }, function(adapter, reader, world, job)
			adapter.BYTES_PER_TURN = #BATCH
			helpers.assert_eq(job.spec.label, "Foreign ledger prefix verification")
			helpers.assert_eq(reader.status, "pending")
			helpers.assert_eq(adapter.poll(reader), "pending")
			helpers.assert_eq(world.cancels, 0, "a pending job is left running")
			local pauses = 0
			local result = job.spec.body({ pause = function() pauses = pauses + 1 end })
			helpers.assert_eq(pauses, 1)
			helpers.assert_eq(result.status, "ready")
			job.spec.on_done(true, result)
			local status, receipt = adapter.poll(reader)
			helpers.assert_eq(status, "ready")
			helpers.assert_eq(receipt.chunk, BATCH)
			helpers.assert_eq(reader.active, false)
			helpers.assert_nil(reader.job)
			helpers.assert_eq(world.cancels, 1)
		end)
	end)

	helpers.it("marks a job that did not complete as failed verification", function()
		started({ bytes = BATCH }, function(adapter, reader, _, job)
			job.spec.on_done(false, nil)
			local status, receipt = adapter.poll(reader)
			helpers.assert_eq(status, "failed")
			helpers.assert_eq(receipt, "verification")
		end)
	end)

	helpers.it("keeps a job that refuses cancellation as pending", function()
		for _, refusal in ipairs({ false, "raise" }) do
			started({ bytes = BATCH }, function(adapter, reader, world, job)
				job.spec.on_done(false, nil)
				world.cancel_result = refusal
				helpers.assert_eq(adapter.poll(reader), "pending")
				helpers.assert_not_nil(reader.job)
				helpers.assert_eq(adapter.close(reader), false)
				world.cancel_result = true
				helpers.assert_eq(adapter.close(reader), true)
				helpers.assert_nil(reader.job)
			end)
		end
	end)

	helpers.it("ignores a completion after the reader was closed", function()
		started({ bytes = BATCH }, function(adapter, reader, _, job)
			helpers.assert_eq(adapter.close(reader), true)
			job.spec.on_done(true, { status = "ready", receipt = {} })
			helpers.assert_eq(reader.status, "cancelled")
			helpers.assert_nil(reader.receipt)
			helpers.assert_eq(job.spec.body({ pause = function() end }).status, "cancelled")
		end)
	end)

	helpers.it("ignores a completion that does not belong to the reader's job", function()
		started({ bytes = BATCH }, function(_, reader, _, job)
			reader.job = {}
			job.spec.on_done(true, { status = "ready", receipt = {} })
			helpers.assert_eq(reader.status, "pending")
		end)
	end)
end)

helpers.describe("foreign ledger snapshot: paced start", function()
	helpers.it("starts only a new reader that owns a stream and no job", function()
		with_reader({ bytes = BATCH }, function(adapter, world)
			local reader = open(adapter, world)
			reader.status = "ready"
			helpers.assert_eq(adapter.start(reader), false)
			reader.status, reader.job = "new", {}
			helpers.assert_eq(adapter.start(reader), false)
			reader.job = nil
			adapter.close(reader)
			reader.status = "new"
			helpers.assert_eq(adapter.start(reader), false)
			helpers.assert_eq(#world.jobs, 0)
		end)
	end)

	helpers.it("fails and releases the stream when the job cannot be scheduled", function()
		for _, refusal in ipairs({ true, "raise" }) do
			with_reader({ bytes = BATCH, job_refused = refusal }, function(adapter, world)
				local reader = open(adapter, world)
				helpers.assert_eq(adapter.start(reader), false)
				helpers.assert_eq(reader.active, false)
				local status, receipt = adapter.poll(reader)
				helpers.assert_eq(status, "failed")
				helpers.assert_eq(receipt, "schedule")
				helpers.assert_eq(world.closes, 1)
			end)
		end
	end)

	helpers.it("names the same cause each time a changed ledger is asked for again", function()
		local ledger = "x\nCOMMIT;\n"
		require("tests.support.diagnostics.foreign_ledger_reader").with(ledger, function(adapter, world)
			world.changed_bytes = ("y"):rep(#ledger)
			local reader = adapter.open("/ledger", #ledger, 0)
			for _ = 1, 2 do
				local status, cause = adapter.advance(reader)
				helpers.assert_eq({ status, cause }, { "failed", "framing" })
			end
		end)
	end)
end)

helpers.describe("a ledger whose last statement is not whole (macOS)", function()
	helpers.it("foreign-ledger-cut: says so, whatever the length of the reads", function()
		local whole = "-- it's a header\nPRAGMA x;\nBEGIN;\nINSERT 'a''\nCOMMIT;\n';\nCOMMIT;\n"
		local cases = {
			{ whole, false }, { whole .. "\n\n \r\n", false }, { whole .. "\n-- === day rollover a -> b ===\n", false },
			{ whole .. whole, false }, { whole .. "BEGIN", true }, { whole .. "\nBEGIN;\nINSERT 'open", true },
			{ whole .. "'", true }, { whole .. "\n-- a comment in the ma", true }, { whole .. "-", true },
		}
		for _, turn in ipairs({ 1, 7, 64 * 1024 }) do
			for _, case in ipairs(cases) do
				with_reader({ bytes = case[1] }, function(adapter, world)
					local kept = adapter.BYTES_PER_TURN
					adapter.BYTES_PER_TURN = turn
					local reader, status, receipt = open(adapter, world), nil, nil
					repeat status, receipt = adapter.advance(reader) until status ~= "pending"
					adapter.BYTES_PER_TURN = kept
					helpers.assert_eq({ status, receipt.cut }, { "ready", case[2] }, turn .. ": " .. case[1])
				end)
			end
		end
	end)
end)
