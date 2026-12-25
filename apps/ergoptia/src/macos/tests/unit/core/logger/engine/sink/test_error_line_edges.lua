--- tests/unit/core/logger/engine/sink/test_error_line_edges.lua

--- ==============================================================================
--- MODULE: Logger Error Line Edges
--- DESCRIPTION:
--- What an ERROR hands to the error window: its text exactly as logged, nothing
--- when the level refused the line, and no hold on the lines that follow it.
--- Also proves the level filter is this module's alone, and what a repeat tick
--- that was not committed gives back.
---
--- WHY:
--- The window is what the user sees. A text that differs from the log, or a window
--- for a line the log refused, sends a bug report in the wrong direction.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOGGER, TRANSPORT = "core.logger.engine.logger", "core.logger.adapters.log_transport"
local CORE, TIMINGS = "core.logger.engine", "core.timing.engine.timings"

--- Runs a body over the real logger, with a transport that queues everything.
local function with_logger(body, prepare)
	helpers.with_stub_scope({ LOGGER, CORE, TRANSPORT, TIMINGS, "hs", "tests.stubs.hs" }, function()
		package.loaded[TRANSPORT] = { start = function() return true end, stop = function() return true end,
			enqueue = function(line) return { line = line } end }
		if prepare then prepare() end
		local logger = helpers.load_with_stubs(LOGGER, { fs = {}, timer = {} })
		local open, original_print = io.open, _G.print
		io.open, _G.print = function() return nil, "no file" end, function() end
		local ok, err = xpcall(body, debug.traceback, logger)
		io.open, _G.print = open, original_print
		if not ok then error(err, 0) end
	end)
end

helpers.describe("logger error window text", function()
	helpers.it("is the text of the line, its percent signs included", function()
		with_logger(function(logger)
			local seen = {}
			logger.set_error_notification_handler(function(_, message) seen[#seen + 1] = message; return true end)
			logger.error("module", "100%% done")
			helpers.assert_eq(seen, { "100%% done" })
		end)
	end)

	helpers.it("is not shown for a line the level refused", function()
		with_logger(function(logger)
			local shown = 0
			logger.set_error_notification_handler(function() shown = shown + 1; return true end)
			logger.set_level(logger.LEVELS.ERROR + 1)
			logger.error("module", "refused")
			helpers.assert_eq(shown, 0)
		end)
	end)

	helpers.it("keeps nothing of the lines written after it", function()
		with_logger(function(logger)
			local kept = setmetatable({}, { __mode = "v" })
			package.loaded[TRANSPORT].enqueue = function(line)
				local record = { line = line }
				kept[1] = record
				return record
			end
			logger.set_level("INFO")
			logger.start_async_sink({})
			logger.error("module", "failure")
			logger.info("module", "after")
			collectgarbage()
			helpers.assert_eq(kept[1], nil)
		end)
	end)
end)

helpers.describe("logger level filter", function()
	helpers.it("is the only one, whatever level the shared core was left at", function()
		with_logger(function(logger)
			local lines = 0
			logger.set_sink(function() lines = lines + 1 end)
			logger.set_level("DEBUG")
			logger.debug("module", "line")
			helpers.assert_eq(lines, 1)
		end, function() require(CORE).set_level("error") end)
	end)
end)

helpers.describe("logger repeat tick", function()
	helpers.it("gives back only a handle", function()
		for _, every in ipairs({ function() return "text", true end, function() error({}, 0) end }) do
			with_logger(function(logger)
				local cancels = 0
				package.loaded[TIMINGS] = { sec = function() return 1 end }
				local armed = logger.enable_repeat_collapsing({ every = every, cancel = function() cancels = cancels + 1 end })
				helpers.assert_eq({ armed, cancels, logger.repeat_collapsing_enabled() }, { false, 0, false })
			end)
		end
	end)
end)

return true
