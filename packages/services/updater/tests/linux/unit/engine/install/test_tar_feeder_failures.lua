--- tests/unit/updater/engine/install/test_tar_feeder_failures.lua

--- ==============================================================================
--- MODULE: Archive Tar Feeder Failures
--- DESCRIPTION:
--- A read, write or close that fails, an archive shorter or longer than sealed,
--- a withdrawn consent or a cancel: tar is stopped and no success is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.feeder_world")

--- Settles every owner of a failed feed and returns its one answer.
local function failed(h, label)
	if h.pending.close then World.answer(h, "close") end
	h.timer.settle()
	h.supervisor.settle()
	helpers.assert_eq(#h.results, 1, label)
	local result = h.results[1]
	helpers.assert_eq({ result.ok, result.error }, { false, "retained tar operation failed" }, label)
	return result.receipt
end

--- The reader's failure with its stage and, when the system named one, its code.
local function receipt(stage, code)
	return { stage = stage, backend = "native_fs", native_errno_domain = "posix",
		failure_provenance = code and "verified" or "unknown", native_errno = code }
end

local function stopped(h, label)
	helpers.assert_eq(h.supervisor.cancels, 1, label)
	helpers.assert_nil(h.pending.write, label)
end

helpers.describe("archive tar feeder read failures", function()
	helpers.it("(feeder-read) stops tar on a failed or impossible read", function()
		for _, case in ipairs({
			{ { "EIO: i/o error, read" }, "EIO" }, { { "ENOSPC" }, "ENOSPC" }, { { "disk on fire" } },
			{ { "note EIO: inside" } }, { { "prefix EIO" } }, { { nil, false } }, { { nil, 7 } },
			{ { nil, "abcdefgh" } },
		}) do
			local h = World.feed(World.new(), { length = 6 })
			World.answer(h, "read", unpack(case[1], 1, 2))
			stopped(h, "read " .. tostring(case[1][1]))
			helpers.assert_eq(failed(h, "read"), receipt("file_read", case[2]))
		end
	end)

	helpers.it("(feeder-length) refuses an archive shorter or longer than it was sealed", function()
		local short = World.feed(World.new(), { length = 6 })
		World.answer(short, "read", nil, "abc")
		World.answer(short, "write")
		World.answer(short, "read", nil, "")
		helpers.assert_nil(short.pending.shutdown, "a short archive never ends tar's input")
		stopped(short)
		helpers.assert_eq(failed(short), receipt("file_read"))
		local long = World.feed(World.new(), { length = 6 })
		World.answer(long, "read", nil, "abcde")
		World.answer(long, "write")
		World.answer(long, "read", nil, "fg")
		stopped(long, "the byte beyond the length is not written")
		helpers.assert_eq(failed(long), receipt("file_read"))
	end)

	helpers.it("(feeder-write) stops tar when the pipe refuses the bytes or their end", function()
		local write = World.feed(World.new())
		World.answer(write, "read", nil, "abc")
		World.answer(write, "write", "EPIPE: broken pipe")
		helpers.assert_eq({ write.supervisor.cancels, write.pending.read }, { 1 })
		helpers.assert_eq(failed(write), receipt("file_write", "EPIPE"))
		local ending = World.feed(World.new(), { length = 1 })
		World.answer(ending, "read", nil, "a")
		World.answer(ending, "write")
		World.answer(ending, "read", nil, "")
		World.answer(ending, "shutdown", "EPIPE")
		helpers.assert_eq(failed(ending), receipt("file_write", "EPIPE"))
	end)
end)

helpers.describe("archive tar feeder withdrawn consent", function()
	--- Carries a feed to one pending request, then withdraws consent.
	local function withdrawn(stage)
		local h = World.feed(World.new(), { length = 3 })
		if stage == "read" then h.active = false; World.answer(h, "read", nil, "abc"); return h end
		World.answer(h, "read", nil, "abc")
		if stage == "write" then h.active = false; World.answer(h, "write"); return h end
		World.answer(h, "write")
		if stage == "end" then h.active = false; World.answer(h, "read", nil, ""); return h end
		World.answer(h, "read", nil, "")
		h.active = false
		World.answer(h, "shutdown")
		return h
	end

	helpers.it("(feeder-consent) goes no further once consent is withdrawn", function()
		for _, stage in ipairs({ "read", "write", "end", "shutdown" }) do
			local h = withdrawn(stage)
			helpers.assert_eq({ h.supervisor.cancels, h.pending.read, h.pending.write, h.pending.shutdown }, { 1 }, stage)
			local kind = stage == "shutdown" and "file_write" or "file_read"
			helpers.assert_eq(failed(h, stage), receipt(kind), stage)
		end
	end)

	helpers.it("(feeder-consent) does not report a success confirmed after consent is gone", function()
		local h = World.feed(World.new())
		World.stream(h)
		h.process.done({ ok = true, stdout = "names" })
		World.answer(h, "close")
		h.active = false
		h.timer.settle()
		h.supervisor.settle()
		helpers.assert_eq(#h.results, 1)
		helpers.assert_eq({ h.results[1].ok, h.results[1].receipt }, { false, receipt("file_read") })
	end)

	helpers.it("(feeder-expiry) stops tar when its deadline fires", function()
		local h = World.feed(World.new())
		h.expire()
		helpers.assert_eq(h.supervisor.cancels, 1)
		World.answer(h, "read", nil, "abc")
		helpers.assert_nil(h.pending.write, "a late read writes nothing")
		helpers.assert_eq(failed(h), receipt("file_read"))
	end)

	helpers.it("(feeder-cancel) stops once and closes the reader after its last request", function()
		local h = World.feed(World.new())
		helpers.assert_eq(h.operation:cancel(), true)
		h.operation:cancel()
		helpers.assert_eq({ h.supervisor.cancels, h.pending.close }, { 1 })
		World.answer(h, "read", nil, "abc")
		helpers.assert_not_nil(h.pending.close)
		helpers.assert_nil(h.pending.write)
		helpers.assert_eq(failed(h), receipt("file_read"))
		helpers.assert_eq(h.counts.close, 1)
	end)

	helpers.it("(feeder-input-cancel) lets the supervisor stop the writer alone", function()
		local h = World.feed(World.new())
		local input = h.process.options.stdin_owner
		helpers.assert_eq(input:cancel(), true)
		helpers.assert_eq({ input:can_close(), input:result().ok }, { false, false })
		World.answer(h, "read", nil, "abc")
		helpers.assert_eq({ input:can_close(), h.pending.write }, { true })
		h.process.done({ ok = true, stdout = "names" })
		World.answer(h, "close")
		h.timer.settle()
		h.supervisor.settle()
		helpers.assert_eq({ #h.results, h.results[1].ok }, { 1, false })
		local done = World.feed(World.new())
		World.stream(done)
		done.process.options.stdin_owner:cancel()
		World.finish(done)
		helpers.assert_eq(done.results[1].ok, true, "a finished stream stays a success")
	end)
end)

helpers.describe("archive tar feeder with a process that ends unheard", function()
	--- A feed whose reader and timer are closed, and whose process ended without saying so.
	local function unheard(prepare)
		local h = World.feed(World.new())
		prepare(h)
		World.answer(h, "close")
		h.timer.settle()
		h.supervisor.physical = true
		helpers.assert_eq({ h.operation:is_settled(), #h.results }, { false, 0 }, "nothing said it ended")
		return h
	end

	helpers.it("(feeder-cancel) looks again at each further cancel", function()
		local h = unheard(function(h)
			h.operation:cancel()
			World.answer(h, "read", nil, "abc")
		end)
		h.operation:cancel()
		helpers.assert_eq({ h.operation:is_settled(), #h.results, h.results[1].ok }, { true, 1, false })
		helpers.assert_eq(h.supervisor.cancels, 1, "it is told to stop once")
	end)

	helpers.it("(feeder-completion) refuses a second report and ends on it", function()
		local h = unheard(function(h)
			World.stream(h)
			h.process.done({ ok = true, stdout = "linux/\n" })
		end)
		h.process.done({ ok = true, stdout = "other/\n" })
		helpers.assert_eq({ h.operation:is_settled(), #h.results, h.results[1].ok }, { true, 1, false })
	end)
end)
