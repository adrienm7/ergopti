--- tests/unit/core/logger/engine/sink/test_handoff_edges.lua

--- ==============================================================================
--- MODULE: Logger Handoff Edges
--- DESCRIPTION:
--- What the logger reads of the launcher's environment, which file it still owns
--- when the native worker takes over, and which line carries the error window once
--- the worker's queue is full.
---
--- WHY:
--- The launcher clears a variable by emptying it. Read as present, it makes a
--- driver started by hand wait for a worker that does not exist.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOGGER, TRANSPORT = "core.logger.engine.logger", "core.logger.adapters.log_transport"
local OWNERS = { LOGGER, "core.logger.engine", TRANSPORT, "hs", "tests.stubs.hs" }
local KEYS = require("core.lifecycle.engine.launcher_environment").managed_keys()

--- Runs a body over the real logger and a transport double, with a silent console.
local function with_logger(body)
	helpers.with_stub_scope(OWNERS, function()
		local transport = { start = function() return true end, stop = function() return true end,
			status = function() return {} end, records = {} }
		function transport.enqueue(line)
			local record = { line = line }
			transport.records[#transport.records + 1] = record
			return record
		end
		package.loaded[TRANSPORT] = transport
		local logger = helpers.load_with_stubs(LOGGER, { fs = {}, timer = { doAfter = function() return {} end } })
		local saved = { io.open, os.date, _G.print }
		_G.print = function() end
		local ok, err = xpcall(body, debug.traceback, logger, transport)
		io.open, os.date, _G.print = table.unpack(saved)
		if not ok then error(err, 0) end
	end)
end

--- A file that raises on a second close, as a real one does.
local function file_double()
	local file, closed = {}, false
	function file:write() assert(not closed, "attempt to use a closed file"); return self end
	function file:flush() return self end
	function file:close() assert(not closed, "attempt to use a closed file"); closed = true; return true end
	return file
end

helpers.describe("logger launcher environment", function()
	helpers.it("takes an empty variable for a missing one, and names each missing one", function()
		with_logger(function(logger)
			helpers.assert_eq({ logger.classify_async_sink_boot_environment(function() return "" end) }, { "standalone" })
			local mode, detail = logger.classify_async_sink_boot_environment(function(name)
				return name == KEYS[1] and "set" or ""
			end)
			helpers.assert_eq({ mode, detail }, { "invalid",
				"managed logger environment is partial; missing " .. table.concat(KEYS, ", ", 2) })
		end)
	end)
end)

helpers.describe("logger file at the handoff", function()
	helpers.it("is not closed twice when the new day's file was refused", function()
		with_logger(function(logger)
			local date, day = os.date, "2026-01-01"
			os.date = function(format, ...) return format == "%Y-%m-%d" and day or date(format, ...) end
			io.open = file_double
			logger.warn("module", "one")
			day = "2026-01-02"
			io.open = function() return nil, "full" end
			logger.warn("module", "two")
			helpers.assert_eq({ logger.start_async_sink({}) }, { true })
		end)
	end)

	helpers.it("is opened again for the lines that follow the worker's stop", function()
		with_logger(function(logger)
			local opened = 0
			io.open = function() opened = opened + 1; return file_double() end
			logger.set_level("INFO")
			logger.info("module", "one")
			logger.start_async_sink({})
			logger.stop_async_sink()
			logger.info("module", "two")
			helpers.assert_eq(opened, 2)
		end)
	end)
end)

helpers.describe("logger error window behind a full queue", function()
	helpers.it("stays with the last line that was queued", function()
		with_logger(function(logger, transport)
			logger.start_async_sink({})
			logger.error("module", "same")
			logger.error("module", "same")
			local accept = transport.enqueue
			transport.enqueue = function(line)
				if line:find("other", 1, true) then return nil, "full" end
				return accept(line)
			end
			logger.error("module", "other")
			local summary = transport.records[#transport.records]
			helpers.assert_eq({ #transport.records, summary.notification and summary.notification.message }, { 2, "other" })
		end)
	end)

	helpers.it("is not owed by a line the logger wrote for itself", function()
		with_logger(function(logger, transport)
			logger.start_async_sink({})
			local rejected = {}
			transport.enqueue = function() return nil, "full", rejected end
			helpers.assert_eq({ logger.build("module", "menu", function() error("x", 0) end) }, {})
			helpers.assert_eq({ rejected.notification, logger.async_sink_status().last_error }, { nil, "full" })
			helpers.assert_eq(logger.async_sink_status().last_error, "full")
		end)
	end)
end)

return true
