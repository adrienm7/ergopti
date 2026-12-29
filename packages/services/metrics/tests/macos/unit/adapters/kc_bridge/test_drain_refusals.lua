--- tests/unit/metrics/adapters/kc_bridge/test_drain_refusals.lua

--- ==============================================================================
--- MODULE: Karabiner Ledger Drain Refusals
--- DESCRIPTION:
--- A drain that fails halfway has already credited the lines before the failure:
--- they are never credited again, the file is closed, and the rest is read with
--- the next append. A ledger the disk refuses is no ledger that does not exist.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.kc_bridge_fixture")

local ABSENT, REFUSED = 2, 13
local LEDGER = "/metrics/karabiner_kc.log"

--- Runs an initialized bridge whose sink fails on demand, with every record.
local function with_bridge(callback)
	fixture.with_context(function(ctx)
		ctx.bridge, ctx.presses, ctx.records = ctx.load(), {}, {}
		local logger = package.loaded["core.logger.engine.logger"]
		for _, level in ipairs({ "error", "trace" }) do
			logger[level] = function(_, message, ...)
				ctx.records[#ctx.records + 1] = level .. ": " .. string.format(message, ...)
			end
		end
		local sink = { log_karabiner_press = function(keycode)
			if ctx.failing == keycode then error("sink refusal") end
			ctx.presses[#ctx.presses + 1] = keycode
		end, log_karabiner_release = function() end }
		assert(ctx.bridge.init({}, sink, {}, {}, function() return true end) == true)
		ctx.records = {}
		callback(ctx)
	end)
end

--- Replaces the opening of the ledger for reading during one call.
local function with_opening(open, body)
	local real = io.open
	io.open = function(path, mode, ...)
		if mode == "r" and path:sub(-#LEDGER) == LEDGER then return open(real, path, mode) end
		return real(path, mode, ...)
	end
	local ok, failure = pcall(body)
	io.open = real
	if not ok then error(failure, 0) end
end

helpers.describe("KC ledger drain refusals", function()
	helpers.it("credits no line again after a sink failed on a later one", function()
		with_bridge(function(ctx)
			ctx.failing = 1
			for _, name in ipairs({ "a", "b", "c" }) do ctx.append(name) end
			ctx.watcher_callback()
			helpers.assert_eq(ctx.presses, { 0 })
			helpers.assert_eq(#ctx.records, 1)
			helpers.assert_contains(ctx.records[1], "sink refusal")
			ctx.append("a")
			ctx.watcher_callback()
			helpers.assert_eq(ctx.presses, { 0, 8, 0 }, "the failed line is lost, the others are counted once")
			helpers.assert_eq(ctx.bridge.get_stats().drained_total, 3)
		end)
	end)

	helpers.it("closes the ledger it read, whether the drain succeeds or fails", function()
		with_bridge(function(ctx)
			for _, failing in ipairs({ false, 0 }) do
				ctx.failing = failing
				ctx.append("a")
				local closed = 0
				with_opening(function(real, path, mode)
					local file = real(path, mode)
					return { seek = function(_, ...) return file:seek(...) end, read = function(_, ...) return file:read(...) end,
						lines = function(_, ...) return file:lines(...) end,
						close = function() closed = closed + 1; return file:close() end }
				end, ctx.watcher_callback)
				helpers.assert_eq(closed, 1)
			end
		end)
	end)

	helpers.it("tells a ledger the disk refuses from one not written yet", function()
		with_bridge(function(ctx)
			for _, case in ipairs({ { ABSENT, "trace: KC log not yet created" }, { REFUSED, "error: KC log could not be opened" } }) do
				ctx.records = {}
				with_opening(function() return nil, "the system's words", case[1] end, ctx.watcher_callback)
				helpers.assert_eq(#ctx.records, 1)
				helpers.assert_contains(ctx.records[1], case[2])
			end
			helpers.assert_contains(ctx.records[1], "the system's words")
			ctx.append("a")
			ctx.watcher_callback()
			helpers.assert_eq(ctx.presses, { 0 }, "what was written meanwhile is read later")
		end)
	end)
end)
