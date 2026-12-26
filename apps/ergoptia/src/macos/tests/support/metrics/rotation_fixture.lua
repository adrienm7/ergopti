--- tests/support/metrics/rotation_fixture.lua

--- ==============================================================================
--- MODULE: Journal Rotation Fixture
--- DESCRIPTION:
--- Runs the real today.log rotation over a temporary file whose handles can be
--- told to refuse one method, and records every formatted line it logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local journal = require("tests.support.metrics.journal_ports")

--- A handle that behaves as the real one except where a fault says otherwise.
local function wrapped(handle, faults)
	local function method(name)
		return function(_, ...)
			if faults[name] then return faults[name](handle, ...) end
			return handle[name](handle, ...)
		end
	end
	return { seek = method("seek"), read = method("read"), write = method("write"),
		close = method("close"), setvbuf = method("setvbuf") }
end

--- @param options table { bytes, ledger, faults = { r = {}, ["a+"] = {} } }
--- @param body function Receives the rotation and the world { path, logs, faults }.
return function(options, body)
	helpers.with_stub_scope(journal.SLOTS, function()
		local world = { logs = {}, faults = options.faults or {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "error" }) do
			logger[level] = function(_, message, ...)
				world.logs[#world.logs + 1] = string.format(message, ...)
			end
		end
		journal.install(logger)
		if options.ledger then package.loaded["core.fs.adapters.ledger_append"] = options.ledger end
		world.path = os.tmpname()
		local file = assert(io.open(world.path, "wb"))
		assert(file:write(options.bytes or ""))
		assert(file:close())
		local real_open = io.open
		io.open = function(target, mode)
			local handle, detail, code = real_open(target, mode)
			local faults = target == world.path and world.faults[mode]
			if handle and faults then return wrapped(handle, faults) end
			return handle, detail, code
		end
		local ok, failure = xpcall(function()
			package.loaded["metrics.engine.journal.rotation"] = nil
			local rotation = require("metrics.engine.journal.rotation")
			rotation.init({ paths = { today_log_path = world.path }, state = {}, recovery_turn_bytes = 65536,
				today_log_date = options.date })
			body(rotation, world)
		end, debug.traceback)
		io.open = real_open
		os.remove(world.path)
		if not ok then error(failure, 0) end
	end)
end
