--- tests/unit/core/timing/engine/test_reload_timing_failures.lua

--- ==============================================================================
--- MODULE: Reload Timing Failure Tests
--- DESCRIPTION:
--- The stamp a Reload leaves for its successor is diagnostics only: whatever
--- the disk answers, mark(), clear() and complete() report it once and never
--- raise. The file port, the shell and the clock are replaced, so each answer
--- of theirs can be given exactly.
--- ==============================================================================

local helpers = require("tests.helpers")

local PORTS = {
	files = "core.fs.adapters.file_system",
	shell = "core.process.adapters.shell_runner",
	storage = "core.fs.adapters.storage",
}
local LOGGER = "core.logger.engine.shim"
local MODULE = "core.timing.engine.reload_timing"
local STAMP = "/state dir/store.json.reload-requested"

--- Runs a case over a fresh module whose ports answer from `disk`.
--- @param body function Called with (timing, disk, log).
local function with_timing(body)
	local restored = { MODULE, PORTS.files, PORTS.shell, PORTS.storage }
	local restore, Logger = helpers.keep_loaded(restored), require(LOGGER)
	local quote = require(PORTS.shell).quote
	local native = { error = Logger.error, info = Logger.info, warn = Logger.warn }
	local log = { error = {}, info = {}, warn = {} }
	-- What the ports answer, and what they were asked.
	local disk = { commands = {}, writes = {}, deletes = {}, mkdir = true, write = true, delete = true }
	for level in pairs(native) do
		Logger[level] = function(tag, format, ...)
			helpers.assert_eq(tag, MODULE, "a report names the module a log search looks for")
			log[level][#log[level] + 1] = string.format(format, ...)
		end
	end
	package.loaded[PORTS.shell] = { quote = quote, run = function(command)
		disk.commands[#disk.commands + 1] = command
		if disk.mkdir == "raises" then error("no shell", 0) end
		return disk.mkdir
	end }
	package.loaded[PORTS.storage] = { path = function() return "/state dir/store.json" end }
	package.loaded[PORTS.files] = {
		write = function(path, content)
			disk.writes[#disk.writes + 1] = { path, content }
			if disk.write == true then disk.content, disk.status = content, "ok" end
			return disk.write
		end,
		read_with_status = function(path)
			assert(path == STAMP, "unexpected read of " .. tostring(path))
			if disk.read_raises then error("I/O error", 0) end
			return disk.content, disk.status or "absent"
		end,
		delete = function(path)
			disk.deletes[#disk.deletes + 1] = path
			return disk.delete
		end,
	}
	local ok, failure = pcall(function()
		package.loaded[MODULE] = nil
		local timing = require(MODULE)
		timing._use_clock(function() return disk.now end)
		disk.now = 5000
		body(timing, disk, log)
	end)
	restore()
	for level, method in pairs(native) do Logger[level] = method end
	if not ok then error(failure, 0) end
end

helpers.describe("reload timing: the request stamp", function()
	helpers.it("is written beside the store, in a folder made first, as whole milliseconds", function()
		with_timing(function(timing, disk, log)
			helpers.assert_eq(timing.path(), STAMP)
			disk.now = 1700000000123.9
			helpers.assert_eq(timing.mark(), true)
			helpers.assert_eq(disk.commands,
				{ helpers.program("mkdir") .. " -p -- '/state dir' 2>/dev/null" })
			helpers.assert_eq(disk.writes, { { STAMP, "ERGOPTI_RELOAD_REQUEST_V1\nrequested_at_ms=1700000000123\n" } })
			helpers.assert_eq(#log.error, 0)
		end)
	end)

	helpers.it("is refused once, without a write, when its folder cannot be made", function()
		for _, answer in ipairs({ false, "raises", "yes" }) do
			with_timing(function(timing, disk, log)
				disk.mkdir = answer
				helpers.assert_eq(timing.mark(), false)
				helpers.assert_eq(disk.writes, {})
				helpers.assert_eq(#log.error, 1)
			end)
		end
	end)

	helpers.it("is refused once when the disk does not take it", function()
		with_timing(function(timing, disk, log)
			disk.write = false
			helpers.assert_eq(timing.mark(), false)
			helpers.assert_eq(#log.error, 1)
		end)
	end)

	helpers.it("clear() answers whether the stamp is gone and reports one that stays", function()
		with_timing(function(timing, disk, log)
			helpers.assert_eq(timing.clear(), true)
			helpers.assert_eq({ disk.deletes, #log.error }, { { STAMP }, 0 })
			disk.delete = false
			helpers.assert_eq(timing.clear(), false)
			helpers.assert_eq(#log.error, 1)
		end)
	end)
end)

helpers.describe("reload timing: boot completion", function()
	helpers.it("an absent stamp is an ordinary start: nothing is removed or reported", function()
		with_timing(function(timing, disk, log)
			helpers.assert_eq(timing.complete(), nil)
			helpers.assert_eq({ #disk.deletes, #log.error, #log.info }, { 0, 0, 0 })
		end)
	end)

	helpers.it("measures from the stamp, retires it and reports the reload once", function()
		with_timing(function(timing, disk, log)
			timing.mark()
			-- A clock that did not advance is a duration of zero, not a step back.
			for _, elapsed in ipairs({ 1200, 0 }) do
				disk.now, disk.deletes, log.info = 5000 + elapsed, {}, {}
				helpers.assert_eq(timing.complete(), elapsed)
				helpers.assert_eq(disk.deletes, { STAMP })
				helpers.assert_eq({ #log.info, #log.error, #log.warn }, { 1, 0, 0 })
				helpers.assert_contains(log.info[1], elapsed .. " ms")
			end
		end)
	end)

	helpers.it("warns when the reload took longer than the shared driver_reload_ms budget", function()
		local budget_ms = require("core.timing.engine.timings").ms("budgets", "driver_reload_ms")
		with_timing(function(timing, disk, log)
			timing.mark()
			disk.now = 5000 + budget_ms
			timing.complete()
			helpers.assert_eq(#log.warn, 0, "the budget itself is not an overrun")
			disk.now = 5001 + budget_ms
			timing.complete()
			helpers.assert_eq(#log.warn, 1)
			helpers.assert_contains(log.warn[1], "reload took " .. (budget_ms + 1) .. " ms (budget " .. budget_ms .. " ms)")
		end)
	end)

	helpers.it("retires a stamp it cannot use, reports it once and measures nothing", function()
		local good = "ERGOPTI_RELOAD_REQUEST_V1\nrequested_at_ms=1\n"
		for _, case in ipairs({
			{ name = "a raising read", read_raises = true },
			{ name = "a refused read", content = good, status = "error" },
			{ name = "a read without content", status = "ok" },
			{ name = "an empty file", content = "", status = "ok" },
			{ name = "another grammar version", content = "ERGOPTI_RELOAD_REQUEST_V2\nrequested_at_ms=1\n", status = "ok" },
			{ name = "a truncated stamp", content = good:sub(1, -2), status = "ok" },
			{ name = "leading bytes", content = "x" .. good, status = "ok" },
		}) do
			with_timing(function(timing, disk, log)
				disk.read_raises, disk.content, disk.status = case.read_raises, case.content, case.status
				helpers.assert_eq(timing.complete(), nil, case.name)
				helpers.assert_eq(disk.deletes, { STAMP }, case.name)
				helpers.assert_eq({ #log.error, #log.info }, { 1, 0 }, case.name)
			end)
		end
	end)

	helpers.it("measures nothing when the clock moved back, and says by how much", function()
		with_timing(function(timing, disk, log)
			timing.mark()
			disk.now = 4999
			helpers.assert_eq(timing.complete(), nil)
			helpers.assert_eq(disk.deletes, { STAMP })
			helpers.assert_eq({ #log.error, #log.info }, { 1, 0 })
			helpers.assert_contains(log.error[1], "lies 1 ms in the future")
		end)
	end)

	helpers.it("reads the daemon's wall clock until a test replaces it", function()
		local restore = helpers.keep_loaded({ "metrics.engine.calendar" })
		package.loaded["metrics.engine.calendar"] = { wall_ms = function() return 777 end }
		local ok, failure = pcall(with_timing, function(timing, disk)
			timing._use_clock(nil)
			timing.mark()
			helpers.assert_eq(disk.writes[1][2], "ERGOPTI_RELOAD_REQUEST_V1\nrequested_at_ms=777\n")
		end)
		restore()
		if not ok then error(failure, 0) end
	end)
end)
