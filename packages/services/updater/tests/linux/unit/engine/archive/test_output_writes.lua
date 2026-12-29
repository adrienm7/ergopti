--- tests/unit/updater/engine/archive/test_output_writes.lua

--- ==============================================================================
--- MODULE: Archive Output Write Tests
--- DESCRIPTION:
--- Every admitted chunk is written exactly once at exact offsets. An invalid,
--- refused or abandoned write is reported as a failure and can never be sealed
--- or resumed as if the file were whole.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.output_world")

local function bound()
	local world = World.new()
	world:begin()
	return world
end

local function assert_failed(world, errno)
	helpers.assert_eq(#world.results, 1)
	helpers.assert_eq(world.results[1].ok, false)
	local failure = world.lease:failure(world.ticket)
	helpers.assert_eq(failure.stage, "file_write")
	helpers.assert_eq(failure.native_errno, errno)
	helpers.assert_eq(world.results[1].receipt.stage, "file_write")
	helpers.assert_eq(world.results[1].receipt.native_errno, errno)
	helpers.assert_eq(world:write("def"), false)
	helpers.assert_true(world.timer_cancels > 0)
end

helpers.describe("Archive output chunk admission", function()
	helpers.it("submits nothing for an unbound, foreign or malformed write", function()
		local world = World.new()
		local function noop() end
		helpers.assert_eq(world.lease:write({}, "abc", noop), false)
		world.ticket = assert(world.lease:begin())
		helpers.assert_eq(world.lease:write(world.ticket, "abc", noop), false)
		local producer = World.producer()
		assert(world.lease:bind(world.ticket, producer))
		helpers.assert_eq(world.lease:write({}, "abc", noop), false)
		for _, chunk in ipairs({ "", 5, string.rep("x", 65537) }) do
			helpers.assert_eq(world.lease:write(world.ticket, chunk, noop), false)
		end
		helpers.assert_eq(world.lease:write(world.ticket, { "a" }, noop), false)
		helpers.assert_eq(world.lease:write(world.ticket, "abc", nil), false)
		helpers.assert_eq(world.lease:write(world.ticket, "abc", true), false)
		assert(world.lease:eof(world.ticket))
		helpers.assert_eq(world.lease:write(world.ticket, "abc", noop), false)
		helpers.assert_eq(#world.writes, 0)
		helpers.assert_eq(world.closes, 0)
	end)

	helpers.it("asks the owner nothing before refusing a write it cannot take", function()
		local world = World.new()
		world.ticket = assert(world.lease:begin())
		local calls = world.current_calls
		helpers.assert_eq(world:write("abc"), false)
		assert(world.lease:bind(world.ticket, World.producer()))
		calls = world.current_calls
		assert(world:write("abc"))
		local submitted = world.current_calls
		helpers.assert_true(submitted > calls)
		helpers.assert_eq(world:write("def"), false)
		helpers.assert_eq(world.current_calls, submitted)
		world:ack(1, nil, 3)
		assert(world.lease:eof(world.ticket))
		local ended = world.current_calls
		helpers.assert_eq(world:write("def"), false)
		helpers.assert_eq(world.current_calls, ended)
	end)

	helpers.it("asks a canceled owner nothing for a late chunk", function()
		local world = bound()
		world.lease:cancel()
		local calls = world.current_calls
		helpers.assert_eq(world.closes, 0)
		helpers.assert_eq(world:write("abc"), false)
		helpers.assert_eq(world.current_calls, calls)
		helpers.assert_eq(#world.writes, 0)
	end)

end)

helpers.describe("Archive output chunk sizes and reentrancy", function()
	helpers.it("accepts one byte and exactly the chunk limit", function()
		for _, size in ipairs({ 1, 65536 }) do
			local world = bound()
			helpers.assert_eq(world:write(string.rep("x", size)), true)
			helpers.assert_eq(world.writes[1].offset, 0)
			helpers.assert_eq(#world.writes[1].chunk, size)
			world:ack(1, nil, size)
			helpers.assert_eq(world.lease:bytes(world.ticket), size)
			helpers.assert_eq(world.results[1].ok, true)
			helpers.assert_nil(world.results[1].receipt)
		end
	end)

	helpers.it("returns false when the owner retires while the write is submitted", function()
		local world = bound()
		world.submit = function(w) w.lease:cancel(); return {} end
		helpers.assert_eq(world:write("abc"), false)
	end)

	helpers.it("refuses a write begun from inside the owner's own probe", function()
		local world = bound()
		local nested
		world.on_current = function(w)
			if nested == nil then
				nested = "asked"
				nested = w.lease:write(w.ticket, "zz", function() end)
			end
		end
		helpers.assert_eq(world:write("abc"), true)
		helpers.assert_eq(nested, false)
		helpers.assert_eq(#world.writes, 1)
		helpers.assert_eq(world.writes[1].chunk, "abc")
	end)
end)

helpers.describe("Archive output write answers", function()
	helpers.it("fails closed on every impossible byte count", function()
		for _, count in ipairs({ 0, -1, 1.5, 4, 0 / 0, math.huge, "3" }) do
			local world = bound()
			assert(world:write("abc"))
			world:ack(1, nil, count)
			helpers.assert_eq(#world.writes, 1, tostring(count))
			helpers.assert_eq(world.lease:bytes(world.ticket), 0, tostring(count))
			assert_failed(world, nil)
		end
	end)

	helpers.it("keeps the errno of a failed write and retires the lease", function()
		local world = bound()
		assert(world:write("abc"))
		world:ack(1, { errno = "EDQUOT" })
		assert_failed(world, "EDQUOT")
		world:finish_stream()
		helpers.assert_eq(world.closes, 1)
		helpers.assert_nil(world.lease:begin(world.ticket))
	end)

	helpers.it("counts a repeated partial acknowledgment once", function()
		local world = bound()
		assert(world:write("abc"))
		world:ack(1, nil, 1)
		world:ack(1, nil, 1)
		helpers.assert_eq(#world.writes, 2)
		helpers.assert_eq(world.lease:bytes(world.ticket), 1)
		world:ack(2, nil, 2)
		helpers.assert_eq(world.lease:bytes(world.ticket), 3)
		helpers.assert_eq(#world.results, 1)
	end)

	helpers.it("fails a write libuv refused to submit, ignoring its late answer", function()
		local world = bound()
		world.submit = function() return nil end
		helpers.assert_eq(world:write("abc"), false)
		assert_failed(world, nil)
		helpers.assert_eq(world.lease:write_pending(world.ticket), false)
		world:ack(1, nil, 3)
		helpers.assert_eq(world.lease:bytes(world.ticket), 0)
		helpers.assert_eq(#world.results, 1)
	end)

end)

helpers.describe("Archive output abandoned writes", function()
	helpers.it("trusts an answer delivered during submission over a nil request", function()
		local world = bound()
		world.submit = function(_, callback) callback(nil, 3); return nil end
		helpers.assert_eq(world:write("abc"), true)
		helpers.assert_eq(world.results[1].ok, true)
		helpers.assert_nil(world.lease:failure(world.ticket))
		helpers.assert_eq(world.timer_cancels, 0)
	end)

	helpers.it("closes the retained file once an abandoned partial write is acknowledged", function()
		local world = bound()
		assert(world:write("abc"))
		world.lease:cancel()
		world:finish_stream()
		helpers.assert_eq(world.closes, 0)
		world:ack(1, nil, 1)
		helpers.assert_eq(world.closes, 1)
		helpers.assert_eq(#world.writes, 1)
		helpers.assert_eq(world.results[1].ok, false)
	end)

	helpers.it("never seals or resumes a chunk abandoned because the stream ended", function()
		local world = bound()
		assert(world:write("abc"))
		world:finish_stream()
		world:ack(1, nil, 1)
		helpers.assert_eq(#world.writes, 1)
		helpers.assert_eq(world.results[1].ok, false)
		helpers.assert_eq(world.lease:write_pending(world.ticket), false)
		helpers.assert_nil(world:seal())
		helpers.assert_eq(#world.hashes, 0)
		helpers.assert_eq(world.timer_cancels, 0, "the refused seal touches nothing")
		helpers.assert_nil(world.lease:begin_continuation(world.ticket, world.producer, "resume",
			function() return true end))
		helpers.assert_eq(#world.truncated, 1)
	end)
end)

helpers.describe("Archive output backpressure admission", function()
	local function admits(action, expected)
		local world = bound()
		local input = World.input()
		world = World.new()
		world:begin(input)
		helpers.assert_eq(world.lease:resume_admit(world.ticket, function()
			action(world, input)
			return true
		end), expected)
		return world
	end

	helpers.it("admits a live attempt and rechecks everything after the source guard", function()
		admits(function() end, true)
		admits(function(world) world.lease:cancel() end, false)
		admits(function(world) assert(world.lease:eof(world.ticket)) end, false)
		admits(function(world) assert(world:write("abc")) end, false)
		admits(function(_, input) input:ack() end, false)
		admits(function(world)
			world:finish_stream()
			assert(world.lease:begin(world.ticket))
		end, false)
	end)

	helpers.it("admits without a guard only while nothing is pending or ended", function()
		local world = World.new()
		helpers.assert_eq(world.lease:resume_admit({}), false)
		world.ticket = assert(world.lease:begin())
		helpers.assert_eq(world.lease:resume_admit(world.ticket), false)
		assert(world.lease:bind(world.ticket, World.producer()))
		helpers.assert_eq(world.lease:resume_admit({}), false)
		helpers.assert_eq(world.lease:resume_admit(world.ticket), true)
		assert(world:write("abc"))
		helpers.assert_eq(world.lease:resume_admit(world.ticket), false)
		world:ack(1, nil, 3)
		assert(world.lease:eof(world.ticket))
		local guarded = false
		helpers.assert_eq(world.lease:resume_admit(world.ticket, function() guarded = true; return true end),
			false)
		helpers.assert_eq(guarded, false)
	end)

	helpers.it("refuses a non-function guard before any further clock read", function()
		local world = bound()
		local clock = world.clock_calls
		assert(world.lease:resume_admit(world.ticket))
		local plain = world.clock_calls - clock
		clock = world.clock_calls
		helpers.assert_eq(world.lease:resume_admit(world.ticket, 5), false)
		helpers.assert_eq(world.clock_calls - clock, plain)
	end)

	helpers.it("refuses a guard that does not answer true", function()
		local world = bound()
		helpers.assert_eq(world.lease:resume_admit(world.ticket, function() return "true" end), false)
		helpers.assert_eq(world.lease:resume_admit(world.ticket, function() error("source gone") end), false)
		helpers.assert_eq(world.timer_cancels, 0)
	end)

	helpers.it("retires the lease when the guard outlives the deadline", function()
		for _, late in ipairs({ function() return 100 end, function() return 0 / 0 end,
			function() return "1" end, function() error("no clock") end }) do
			local world = bound()
			helpers.assert_eq(world.lease:resume_admit(world.ticket, function()
				world.on_clock = late
				return true
			end), false)
			helpers.assert_eq(world.timer_cancels, 1)
		end
	end)
end)
