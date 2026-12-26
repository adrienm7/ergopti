--- tests/unit/platform/input/evdev_reader/test_waits.lua

--- ==============================================================================
--- MODULE: evdev Reader, waiting for input
--- DESCRIPTION:
--- poll(2) over one device, over every open device, and together with the event
--- sources of the idle loop's companions, against a modelled kernel.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local POLL = Kernel.POLL
local KEY = Kernel.event(1, 30, 1)

--- Opens `count` devices named "1".."count", each in the slot of its name.
--- @param count integer
--- @param body function Called with (reader, kernel, devices).
local function with_devices(count, body)
	local devices = {}
	for index = 1, count do devices[tostring(index)] = { queue = {} } end
	Kernel.with_reader(devices, function(reader, kernel)
		for index = 1, count do helpers.assert_eq(reader.open(tostring(index), tostring(index)), true) end
		body(reader, kernel, devices)
	end)
end

--- A companion over its own poll records.
--- @param rows table { { fd, events }, ... }
--- @return table companion With `records` and the number of `finished` waits.
local function companion_of(rows)
	local companion = { records = Kernel.records(rows), finished = 0 }
	companion.begin = function() return companion.records, #rows end
	companion.finish = function() companion.finished = companion.finished + 1 end
	return companion
end

--- The descriptors of the last wait, in ascending order.
local function polled(kernel)
	local fds = {}
	for index, record in ipairs(kernel.waits[#kernel.waits].records) do fds[index] = record.fd end
	table.sort(fds)
	return fds
end




-- ===================================
-- ===================================
-- ======= 1/ One Device =============
-- ===================================
-- ===================================

helpers.describe("evdev_reader wait on one device", function()
	helpers.it("answers whether that device has something to read", function()
		with_devices(2, function(reader, kernel, devices)
			devices["1"].queue[1] = KEY
			helpers.assert_eq(reader.wait_readable(5, "1"), true)
			helpers.assert_eq(kernel.waits[1], { records = { { fd = 0, events = POLL.IN } }, timeout_ms = 5 })
			helpers.assert_eq(reader.wait_readable(-1, "2"), false)
			helpers.assert_eq(kernel.waits[2], { records = { { fd = 1, events = POLL.IN } }, timeout_ms = -1 })
			reader.wait_readable(nil, "2")
			helpers.assert_eq(kernel.waits[3].timeout_ms, 0, "no timeout given is no wait")
			helpers.assert_eq(reader.wait_readable(5, "never opened"), false)
			helpers.assert_eq(#kernel.waits, 3, "nothing is asked about a closed device")
		end)
	end)

	helpers.it("is not readable when poll fails, raises or answers something else", function()
		with_devices(1, function(reader, kernel)
			for _, answer in ipairs({ -1, 0, "nothing" }) do
				kernel.faults.poll = function() return answer end
				helpers.assert_eq(reader.wait_readable(5, "1"), false, "poll answered " .. answer)
			end
			kernel.faults.poll = function() error("poll raised", 0) end
			helpers.assert_eq(reader.wait_readable(5, "1"), false)
			kernel.faults.poll = function()
				return reader.wait_readable(5, "1") == false and reader.close("1") == false and 2 or 0
			end
			helpers.assert_eq(reader.wait_readable(5, "1"), true, "a wait in flight refuses a second one and a close")
			helpers.assert_eq(reader.close("1"), true, "and releases the reader")
		end)
	end)

	helpers.it("lets a caller read at once when its backend cannot wait", function()
		Kernel.with_reader({}, function(reader)
			local backend = { open = function() return 3 end }
			reader._set_backend(backend)
			helpers.assert_eq(reader.open("/custom"), true)
			helpers.assert_eq(reader.wait_readable(5), true)
			backend.poll = function() return 1 end
			helpers.assert_eq(reader.wait_readable(5), false, "only a plain true is readiness")
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 2/ Every Device ===========
-- ===================================
-- ===================================

helpers.describe("evdev_reader wait on every device", function()
	helpers.it("wakes for any device, the first and the last included", function()
		with_devices(3, function(reader, kernel, devices)
			helpers.assert_eq({ reader.wait_any_readable(25) }, { false, false }, "nothing to read")
			helpers.assert_eq(kernel.waits[1].timeout_ms, 25)
			helpers.assert_eq(polled(kernel), { 0, 1, 2 })
			for _, name in ipairs({ "1", "2", "3" }) do
				devices[name].queue[1] = KEY
				helpers.assert_eq({ reader.wait_any_readable(25) }, { true, true }, "device " .. name)
				devices[name].queue[1] = nil
			end
			devices["2"].unplugged = true
			helpers.assert_eq({ reader.wait_any_readable(25) }, { true, true }, "an unplugged device wakes the pump")
		end)
	end)

	helpers.it("answers nothing when the wait failed", function()
		with_devices(1, function(reader, kernel)
			for _, answer in ipairs({ -1, "nothing" }) do
				kernel.faults.poll = function() return answer, 4 end
				helpers.assert_eq({ reader.wait_any_readable(25) }, {}, "poll answered " .. answer)
			end
			kernel.faults.poll = function() return reader.wait_any_readable(0) == nil and 0 or 1 end
			helpers.assert_eq(reader.wait_any_readable(25), false, "a wait inside a wait is refused")
			kernel.faults.poll = nil
			helpers.assert_eq(reader.wait_any_readable(25), false, "and the reader is free again")
		end)
	end)

	helpers.it("allocates its poll records once and doubles them when they are full", function()
		with_devices(19, function(reader, kernel)
			local grown = {}
			for count = 19, 1, -1 do grown[count] = tostring(count) end
			for index = 9, 19 do reader.close(grown[index]) end
			local start = #kernel.allocations
			for _, case in ipairs({ { 8, 0 }, { 9, 1 }, { 18, 1 }, { 19, 2 }, { 19, 2 } }) do
				for index = 1, case[1] do reader.open(grown[index], grown[index]) end
				helpers.assert_eq(reader.wait_any_readable(0), false)
				helpers.assert_eq(#polled(kernel), case[1])
				helpers.assert_eq(#kernel.allocations - start, case[2], "allocations for " .. case[1] .. " devices")
			end
		end)
	end)

	helpers.it("hands a backend exactly the open descriptors, and no groups without a companion", function()
		Kernel.with_reader({}, function(reader)
			local seen
			reader._set_backend({ open = function(path) return path end, close = function() end,
				poll_many = function(fds, count, timeout, groups, group_count)
					seen = { #fds, count, timeout, groups == nil, group_count }
					return false, "unknown"
				end })
			for _, path in ipairs({ "a", "b", "c", "d" }) do reader.open(path, path) end
			helpers.assert_eq({ reader.wait_any_readable(9) }, { false, "unknown" })
			helpers.assert_eq(seen, { 4, 4, 9, true, 0 })
			reader.close("a"); reader.close("b"); reader.close("c")
			reader.wait_any_readable(9)
			helpers.assert_eq(seen, { 1, 1, 9, true, 0 }, "closed devices leave the list")
			reader.close("d")
			helpers.assert_eq({ reader.wait_any_readable(9) }, {}, "no device, no wait")
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Companions =============
-- ===================================
-- ===================================

helpers.describe("evdev_reader wait companions", function()
	helpers.it("polls each companion's descriptors with its own events and returns its answers", function()
		with_devices(2, function(reader, kernel)
			local loop = companion_of({ { 50, POLL.IN }, { 51, POLL.OUT } })
			local bus = companion_of({ { 60, POLL.OUT } })
			kernel.ready = { [51] = POLL.OUT, [60] = POLL.IN }
			helpers.assert_eq({ reader.wait_any_readable(9, { loop, bus }) }, { true, false }, "a companion woke it")
			helpers.assert_eq({ loop.records[0].revents, loop.records[1].revents, bus.records[0].revents },
				{ 0, POLL.OUT, 0 }, "the bus asked for another event than the one that came")
			helpers.assert_eq(polled(kernel), { 0, 1, 50, 51, 60 })
			kernel.ready = { [50] = POLL.IN, [60] = POLL.OUT }
			helpers.assert_eq({ reader.wait_any_readable(9, { loop, bus }) }, { true, false })
			helpers.assert_eq({ loop.records[0].revents, loop.records[1].revents, bus.records[0].revents },
				{ POLL.IN, 0, POLL.OUT })
			helpers.assert_eq({ loop.finished, bus.finished }, { 2, 2 })
		end)
	end)

	helpers.it("polls more companion descriptors than the first array holds", function()
		with_devices(1, function(reader, kernel)
			local rows = {}
			for index = 1, 12 do rows[index] = { 100 + index, POLL.IN } end
			kernel.ready[112] = POLL.IN
			local wide = companion_of(rows)
			helpers.assert_eq({ reader.wait_any_readable(9, { wide }) }, { true, false })
			helpers.assert_eq(#polled(kernel), 13)
			helpers.assert_eq(wide.records[11].revents, POLL.IN)
			kernel.faults.poll = function() return -1, 4 end
			helpers.assert_eq({ reader.wait_any_readable(9, { wide }) }, {})
			helpers.assert_eq(wide.finished, 2, "a failed wait still finishes its companions")
		end)
	end)

	helpers.it("accepts a companion that has no descriptor this time", function()
		with_devices(1, function(reader, kernel)
			for name, begin in pairs({
				nothing = function() return nil end, ["a count alone"] = function() return nil, 3 end,
				["no count"] = function() return Kernel.records({ { 50, POLL.IN } }) end,
			}) do
				helpers.assert_eq(reader.wait_any_readable(9, { { begin = begin, finish = function() end } }), false, name)
				helpers.assert_eq(polled(kernel), { 0 }, name)
			end
		end)
	end)

	helpers.it("shortens the wait to the nearest deadline of its companions", function()
		with_devices(1, function(reader, kernel)
			local function waited(timeout, ...)
				local companions = {}
				for index, limit in ipairs({ ... }) do
					companions[index] = { begin = function() return nil, 0, limit end, finish = function() end }
				end
				reader.wait_any_readable(timeout, companions)
				return kernel.waits[#kernel.waits].timeout_ms
			end
			for _, case in ipairs({ { 250, 0, waits = 0 }, { 250, 40, 90, waits = 40 }, { 250, 90, 40, waits = 40 },
				{ 250, 300, waits = 250 }, { 250, -1, waits = 250 }, { 250, -0.5, waits = 250 }, { 250, "soon", waits = 250 } }) do
				helpers.assert_eq(waited(case[1], case[2], case[3]), case.waits, "deadline " .. tostring(case[2]))
			end
		end)
	end)
end)

helpers.describe("evdev_reader wait companion failures", function()
	helpers.it("retires a companion that fails to finish, and keeps the others", function()
		with_devices(1, function(reader, kernel)
			local broken, healthy = companion_of({ { 50, POLL.IN } }), companion_of({ { 51, POLL.IN } })
			broken.finish = function() error("finish refused", 0) end
			Kernel.take_levels(kernel)
			helpers.assert_eq(reader.wait_any_readable(9, { broken, healthy }), false)
			helpers.assert_eq(kernel.log[1].level, "error")
			helpers.assert_contains(kernel.log[1].text, "finish refused")
			helpers.assert_eq(polled(kernel), { 0, 50, 51 })
			reader.wait_any_readable(9, { broken, healthy })
			helpers.assert_eq(polled(kernel), { 0, 51 }, "the broken one is no longer polled")
			helpers.assert_eq({ #kernel.log, healthy.finished }, { 1, 2 }, "and was reported once")
		end)
	end)

	helpers.it("reports a companion that cannot begin, with its reason", function()
		with_devices(1, function(reader, kernel)
			Kernel.take_levels(kernel)
			local broken = { begin = function() error("prepare refused", 0) end, finish = function() end }
			helpers.assert_eq(reader.wait_any_readable(9, { broken }), false)
			helpers.assert_eq(kernel.log[1].level, "error")
			helpers.assert_contains(kernel.log[1].text, "prepare refused")
			reader.wait_any_readable(9, { broken })
			helpers.assert_eq(#kernel.log, 1)
		end)
	end)

	helpers.it("keeps neither a companion nor its records after the waits that used them", function()
		with_devices(1, function(reader)
			local alive = setmetatable({}, { __mode = "k" })
			local function wait_with_two()
				local companions = {}
				for index = 1, 2 do
					local records = Kernel.records({ { 50, POLL.IN } })
					alive[records] = true
					companions[index] = { begin = function() return records, 1 end, finish = function() end }
					alive[companions[index]] = true
				end
				reader.wait_any_readable(0, companions)
			end
			wait_with_two()
			reader.wait_any_readable(0)
			-- Code LuaJIT compiled meanwhile holds the objects it met.
			if type(jit) == "table" then jit.flush() end
			collectgarbage(); collectgarbage()
			helpers.assert_nil(next(alive), "a finished companion can be collected")
		end)
	end)

	helpers.it("blames the caller for a malformed companion list", function()
		with_devices(1, function(reader, kernel)
			local finish = function() end
			for _, case in ipairs({
				{ list = 5, text = "wait companions must be an array" },
				{ list = { 5 }, text = "a wait companion needs begin() and finish()" },
				{ list = { { finish = finish } }, text = "a wait companion needs begin() and finish()" },
				{ list = { { begin = finish } }, text = "a wait companion needs begin() and finish()" },
			}) do
				local accepted, reason = pcall(function() local ready = reader.wait_any_readable(9, case.list); return ready end)
				helpers.assert_eq(accepted, false)
				helpers.assert_contains(reason, "test_waits.lua", "the error points at the calling line")
				helpers.assert_contains(reason, case.text)
			end
			helpers.assert_eq(#kernel.waits, 0)
		end)
	end)
end)
