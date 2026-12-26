--- tests/unit/metrics/engine/journal/test_journal_read_failures.lua

--- ==============================================================================
--- MODULE: Journal Read and Open Failures
--- DESCRIPTION:
--- A read that fails at any step must say so and keep the cursor, never answer
--- that the journal was read to its end: the rotation deletes a journal it
--- believes consumed. A handle that cannot be made unbuffered is closed.
--- ==============================================================================

local helpers = require("tests.helpers")

local journal = require("tests.support.metrics.journal_ports")

local ROW = '{"type":"shortcut","timestamp":"2026-03-04 10:00:00.000","key":"k"}\n'

--- A handle that behaves as the real one except where a fault says otherwise.
--- @param handle file*
--- @param faults table Method name to replacement function.
--- @param calls table Receives the name of each closed handle.
--- @return table
local function wrapped(handle, faults, calls)
	local function method(name)
		return function(_, ...)
			if name == "close" then calls.closed = (calls.closed or 0) + 1 end
			if faults[name] then return faults[name](handle, ...) end
			return handle[name](handle, ...)
		end
	end
	return { seek = method("seek"), read = method("read"), write = method("write"),
		close = method("close"), setvbuf = method("setvbuf") }
end

--- Runs a body over a rotation whose journal handles follow `faults`.
--- @param options table { bytes, faults = { r = {}, ["a+"] = {} } }
--- @param body function Receives the rotation, its path, the warnings and the calls.
local function with_rotation(options, body)
	helpers.with_stub_scope(journal.SLOTS, function()
		local warnings = {}
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, message) warnings[#warnings + 1] = message end
		logger.error = logger.warn
		journal.install(logger)
		local path = os.tmpname()
		if options.bytes then
			local file = assert(io.open(path, "wb"))
			assert(file:write(options.bytes))
			assert(file:close())
		else
			os.remove(path)
		end
		local real_open, calls = io.open, {}
		io.open = function(target, mode)
			local faults = target == path and (options.faults or {})[mode]
			local handle, detail, code = real_open(target, mode)
			if handle and faults then return wrapped(handle, faults, calls) end
			return handle, detail, code
		end
		local ok, failure = xpcall(function()
			package.loaded["metrics.engine.journal.rotation"] = nil
			local rotation = require("metrics.engine.journal.rotation")
			rotation.init({ paths = { today_log_path = path }, state = {}, recovery_turn_bytes = 65536 })
			body(rotation, path, warnings, calls)
		end, debug.traceback)
		io.open = real_open
		os.remove(path)
		if not ok then error(failure, 0) end
	end)
end

--- Asserts a read that did not commit.
--- @param rotation table
local function assert_failed_read(rotation)
	local rows, offset, status = rotation.read_new_entries()
	helpers.assert_eq(#rows, 0)
	helpers.assert_eq(offset, 0)
	helpers.assert_eq(status, rotation.READ_STATUS_FAILED)
	helpers.assert_eq(rotation.get_offset(), 0)
end

helpers.describe("journal read: a failing step keeps the cursor", function()
	local cases = {
		["the size cannot be asked"] = { seek = function(handle, whence, at)
			if whence == "end" then return nil, "refused" end
			return handle:seek(whence, at)
		end },
		["a line cannot be read"] = { read = function() return nil, "I/O error" end },
		["the close is refused"] = { close = function(handle) handle:close(); return nil, "refused" end },
	}
	for name, faults in pairs(cases) do
		helpers.it("answers a failure when " .. name, function()
			with_rotation({ bytes = ROW, faults = { r = faults } }, assert_failed_read)
		end)
	end

	helpers.it("reads a journal that does not exist yet as its own end", function()
		with_rotation({ faults = { ["a+"] = { setvbuf = function() return nil, "refused" end } } },
			function(rotation, path)
				os.remove(path)
				local rows, offset, status = rotation.read_new_entries()
				helpers.assert_eq(#rows, 0)
				helpers.assert_eq(offset, 0)
				helpers.assert_eq(status, rotation.READ_STATUS_EOF)
			end)
	end)
end)

helpers.describe("journal handle: what cannot be configured", function()
	helpers.it("closes a handle it cannot make unbuffered and refuses the row", function()
		with_rotation({ faults = { ["a+"] = { setvbuf = function() return nil, "refused" end } } },
			function(rotation, _, _, calls)
				helpers.assert_eq(rotation.append_log({ type = "shortcut", key = "a" }), false)
				helpers.assert_eq(calls.closed, 2, "the handle of the start and the one of the row")
			end)
	end)

	helpers.it("says a second start is ignored", function()
		with_rotation(nil or {}, function(rotation, path, warnings)
			rotation.init({ paths = { today_log_path = path }, state = {}, recovery_turn_bytes = 65536 })
			helpers.assert_eq(#warnings, 1)
		end)
	end)
end)
