--- tests/unit/core/logger/engine/sink/test_callback_sites.lua

--- ==============================================================================
--- MODULE: Timer Callback Sites
--- DESCRIPTION:
--- Which source line a slow or counted timer callback is named by, how often that
--- name is worked out, and the exact text of a hold without phases.
---
--- WHY:
--- The name is all a field report says of a stall. The line of another function
--- sends the search to the wrong file, and working the name out on every tick adds
--- the very wait it reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.logger.runtime_capture_fixture")

local with_capture, MS = Fixture.with_capture, Fixture.MS

--- A callback defined in another file, holding one upvalue.
local function callback_in(source, held)
	return assert(load("local held = ...; return function() if held then held() end end", "@" .. source))(held)
end

--- Runs a callback once through a guarded timer.
local function run(f, fn)
	f.timer.new(1, fn)
	f.built[#f.built][2]()
end

helpers.describe("logger callback sites", function()
	helpers.it("name the callback itself unless the scheduler wrapped it", function()
		with_capture(function(logger, f)
			local function hold() f.now = f.now + 300 * MS end
			run(f, callback_in("owner.lua", hold))
			helpers.assert_eq(logger.worst_timer_hold().site, "owner.lua:1")
		end)
	end)

	helpers.it("name the owner behind the scheduler, whichever value it holds comes first", function()
		with_capture(function(logger, f)
			local wrapper = assert(load("local name, held = ...; return function() return name, held() end",
				"@timer_scheduler.lua"))("after", callback_in("owner.lua"))
			logger.begin_callback_accounting()
			run(f, wrapper)
			helpers.assert_eq(logger.end_callback_accounting()[1].site, "owner.lua:1")
		end)
	end)

	helpers.it("keep the scheduler's own line when it wrapped no other function", function()
		with_capture(function(logger, f)
			local inner = callback_in("timer_scheduler_inner.lua")
			logger.begin_callback_accounting()
			run(f, callback_in("timer_scheduler.lua", inner))
			helpers.assert_eq(logger.end_callback_accounting()[1].site, "timer_scheduler.lua:1")
		end)
	end)

	helpers.it("are worked out once per callback, and forgotten with it", function()
		with_capture(function(logger, f)
			local reads, getinfo = 0, debug.getinfo
			local kept = setmetatable({}, { __mode = "v" })
			logger.begin_callback_accounting()
			do
				local fn = callback_in("owner.lua")
				kept[1] = fn
				debug.getinfo = function(...) reads = reads + 1; return getinfo(...) end
				run(f, fn)
				run(f, fn)
				debug.getinfo = getinfo
			end
			f.built = {}
			f.collect()
			helpers.assert_eq({ kept[1], reads }, { nil, 1 })
			helpers.assert_eq(reads, 1)
			helpers.assert_eq(logger.end_callback_accounting()[1].count, 2)
		end)
	end)

	helpers.it("are listed by name when their times are equal", function()
		with_capture(function(logger, f)
			logger.begin_callback_accounting()
			local expected = {}
			for index = 1, 9 do
				run(f, callback_in("owner" .. (10 - index) .. ".lua"))
				expected[index] = "owner" .. index .. ".lua:1"
			end
			local listed = {}
			for index, entry in ipairs(logger.end_callback_accounting()) do listed[index] = entry.site end
			helpers.assert_eq(listed, expected)
		end)
	end)
end)

helpers.describe("logger callback reports", function()
	helpers.it("say nothing of phases when the hold had none", function()
		with_capture(function(_, f)
			run(f, callback_in("owner.lua", function() f.now = f.now + 300 * MS end))
			helpers.assert_eq(f.take(), { "[INFO] [runtime] Main-thread hold of 300 ms in an hs.timer.new callback (owner.lua:1). Lua heap 2->2 MB." })
		end)
	end)
end)

helpers.describe("logger modal call", function()
	helpers.it("raises the text it was given, unchanged", function()
		with_capture(function(logger)
			local ok, err = pcall(logger.run_modal, function() error("plain", 0) end)
			helpers.assert_eq({ ok, err }, { false, "plain" })
		end)
	end)
end)

return true
