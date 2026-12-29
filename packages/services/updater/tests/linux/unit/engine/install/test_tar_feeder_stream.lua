--- tests/unit/updater/engine/install/test_tar_feeder_stream.lua

--- ==============================================================================
--- MODULE: Archive Tar Feeder Stream
--- DESCRIPTION:
--- The bytes go to tar in bounded chunks, exactly the sealed length, and the
--- success is reported only once every native owner confirmed it is over.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.feeder_world")

local function result_of(h)
	helpers.assert_eq(#h.results, 1, "one answer")
	local result = h.results[1]
	return { result.ok, result.stdout, result.error, result.exit_code, result.receipt and result.receipt.stage }
end

helpers.describe("archive tar feeder stream", function()
	helpers.it("(feeder-chunks) reads at most what is left, one chunk in flight", function()
		local h = World.feed(World.new(), { length = 6 })
		local read = h.pending.read
		helpers.assert_eq({ read.reader, read.capacity, read.offset }, { 7, 7, 0 })
		World.answer(h, "read", nil, "abcd")
		helpers.assert_nil(h.pending.read, "no read while the write is unacknowledged")
		helpers.assert_eq(h.pending.write.chunk, "abcd")
		helpers.assert_true(h.pending.write.handle == h.pipe)
		World.answer(h, "write")
		helpers.assert_eq({ h.pending.read.capacity, h.pending.read.offset }, { 3, 4 })
		World.answer(h, "read", nil, "ef")
		World.answer(h, "write")
		helpers.assert_eq({ h.pending.read.capacity, h.pending.read.offset }, { 1, 6 })
		World.answer(h, "read", nil, "")
		helpers.assert_true(h.pending.shutdown.handle == h.pipe)
		World.answer(h, "shutdown")
		helpers.assert_eq(h.pending.close.reader, 7)
		World.finish(h)
		helpers.assert_eq(result_of(h), { true, "linux/\n" })
		helpers.assert_eq({ h.counts.read, h.counts.write, h.counts.shutdown, h.counts.close }, { 3, 2, 1, 1 })
	end)

	helpers.it("(feeder-chunks) never asks for more than one bounded chunk", function()
		local h = World.feed(World.new(), { length = 1000000 })
		helpers.assert_eq(h.pending.read.capacity, 65536)
		World.answer(h, "read", nil, string.rep("x", 65536))
		World.answer(h, "write")
		helpers.assert_eq({ h.pending.read.capacity, h.pending.read.offset }, { 65536, 65536 })
	end)

	helpers.it("(feeder-result) reports the listing and the operation's own facts", function()
		local h = World.complete(nil, nil, { ok = true, stdout = "names\n", exit_code = 9 })
		helpers.assert_eq(result_of(h), { true, "names\n" })
		helpers.assert_true(h.operation.result == h.results[1])
		helpers.assert_eq(h.operation:is_settled(), true)
		local failed = World.complete(nil, nil, { ok = false, stdout = "partial" })
		helpers.assert_eq(result_of(failed), { false, "partial", "retained tar operation failed" })
		local zstd = World.complete({ ollama = true }, { mode = "extract" }, { ok = true, stdout = "", exit_code = 0 })
		helpers.assert_eq(result_of(zstd), { true, "", nil, 0 })
		local broken = World.complete({ ollama = true }, { mode = "extract" },
			{ ok = false, stdout = "", exit_code = 2 })
		helpers.assert_eq(result_of(broken), { false, "", "retained tar operation failed", 2 })
	end)

	helpers.it("(feeder-result) refuses a process report that is not one closed result", function()
		local reports = {
			false, "done", { stdout = "" }, { ok = "true", stdout = "" }, { ok = true }, { ok = true, stdout = 7 },
		}
		for index, report in ipairs(reports) do
			local h = World.feed(World.new())
			World.stream(h)
			h.process.done(report)
			World.answer(h, "close")
			h.timer.settle()
			h.supervisor.settle()
			helpers.assert_eq(result_of(h), { false, nil, "retained tar operation failed" }, "report " .. index)
		end
		for index, report in ipairs({ { ok = true, stdout = "" }, { ok = true, stdout = "", exit_code = "0" },
			{ ok = true, stdout = "", exit_code = 1 }, { ok = false, stdout = "", exit_code = 1.5 } }) do
			local h = World.complete({ ollama = true }, { mode = "extract" }, report)
			helpers.assert_eq(result_of(h), { false, nil, "retained tar operation failed" }, "zstd " .. index)
		end
	end)

	helpers.it("(feeder-result) refuses a process that reported twice", function()
		local h = World.feed(World.new())
		World.stream(h)
		h.process.done({ ok = true, stdout = "first" })
		h.process.done({ ok = true, stdout = "second" })
		World.answer(h, "close")
		h.timer.settle()
		h.supervisor.settle()
		helpers.assert_eq(result_of(h), { false, nil, "retained tar operation failed" })
	end)
end)

helpers.describe("archive tar feeder settlement", function()
	helpers.it("(feeder-settlement) answers only after the reader, timer and process are over", function()
		local orders = { { "close", "timer", "supervisor" }, { "supervisor", "close", "timer" },
			{ "timer", "supervisor", "close" } }
		for index, order in ipairs(orders) do
			local h = World.feed(World.new())
			local told = 0
			h.operation:on_settled(function() told = told + 1 end)
			World.stream(h)
			h.process.done({ ok = true, stdout = "names" })
			for step, name in ipairs(order) do
				helpers.assert_eq({ #h.results, told, h.operation:is_settled() }, { 0, 0, false },
					index .. " before step " .. step)
				if name == "close" then World.answer(h, "close") else h[name].settle() end
			end
			helpers.assert_eq({ #h.results, told, h.operation:is_settled() }, { 1, 1, true }, "order " .. index)
			h.supervisor.settle()
			h.timer.settle()
			helpers.assert_eq({ #h.results, told }, { 1, 1 })
		end
	end)

	helpers.it("(feeder-timer) disarms its deadline before it answers", function()
		local h = World.feed(World.new())
		World.stream(h)
		h.process.done({ ok = true, stdout = "" })
		World.answer(h, "close")
		h.supervisor.settle()
		helpers.assert_eq(h.timer.cancels, 1)
		helpers.assert_eq(#h.results, 0)
		h.timer.settle()
		helpers.assert_eq(#h.results, 1)
	end)

	helpers.it("(feeder-listeners) tells listeners once and late ones at once", function()
		local h = World.feed(World.new())
		helpers.assert_eq(h.operation:on_settled("no"), false)
		local order = {}
		helpers.assert_eq(h.operation:on_settled(function() error("listener failed") end), true)
		h.operation:on_settled(function() order[#order + 1] = "kept" end)
		World.stream(h)
		World.finish(h)
		helpers.assert_eq(h.operation:on_settled(function() order[#order + 1] = "late" end), true)
		helpers.assert_eq(order, { "kept", "late" })
	end)

	helpers.it("(feeder-input) lets the process supervisor follow the pipe's writer", function()
		local h = World.feed(World.new())
		local input = h.process.options.stdin_owner
		local told = 0
		helpers.assert_eq(input:on_settled("no"), false)
		helpers.assert_eq(input:on_settled(function() told = told + 1 end), true)
		helpers.assert_eq({ input:can_close(), input:is_settled(), input:result().ok }, { false, false, false })
		World.stream(h)
		helpers.assert_eq({ input:can_close(), input:is_settled(), input:result().ok, told }, { true, false, true, 0 })
		World.answer(h, "close")
		helpers.assert_eq({ input:is_settled(), told }, { true, 1 })
		input:on_settled(function() told = told + 10 end)
		helpers.assert_eq(told, 11)
		World.finish(h)
		helpers.assert_eq(told, 11)
	end)
end)
