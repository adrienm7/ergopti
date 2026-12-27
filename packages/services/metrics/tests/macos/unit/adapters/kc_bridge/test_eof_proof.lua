--- tests/unit/metrics/adapters/kc_bridge/test_eof_proof.lua

--- ==============================================================================
--- MODULE: Karabiner Ledger End-of-File Proof
--- DESCRIPTION:
--- metrics.adapters.kc_bridge may only count keys written while it runs. Until
--- it has read where the ledger ends, it refuses to start, moves no cursor and
--- says why; what was written meanwhile is skipped once, and reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.kc_bridge_fixture")
local refusals = require("tests.support.kc_bridge_refusals")

local CAUSE = "injected cause"

--- Runs a scenario on a loaded bridge that records its rows and its log.
local function with_bridge(callback)
	fixture.with_context(function(ctx)
		ctx.bridge, ctx.rows = ctx.load(), {}
		local lines = refusals.record({ "info", "debug", "warn", "error" })
		local sink = {
			log_karabiner_press = function(keycode) ctx.rows[#ctx.rows + 1] = keycode end,
			log_karabiner_release = function() end,
		}
		function ctx.init()
			return ctx.bridge.init({ active_app_name = "Notes" }, sink, {}, {}, function() return true end)
		end
		--- Counts the records of a fragment written since the last forget().
		local seen = 0
		function ctx.logged(fragment) return refusals.count({ table.unpack(lines, seen + 1) }, fragment) end
		function ctx.forget() seen = #lines end
		callback(ctx)
	end)
end

--- A reader whose measure or closing is replaced.
local function reader(seek, close)
	return function(real, path)
		local file = real(path, "r")
		return {
			seek = seek or function(_, ...) return file:seek(...) end,
			close = function()
				file:close()
				if close then return close() end
				return true
			end,
		}
	end
end

-- Each way the system can refuse the proof.
local REFUSALS = {
	{ "open refused", function() return nil, CAUSE end },
	{ "open raised", function() error(CAUSE) end },
	{ "end not measured", reader(function() return nil, CAUSE end) },
	{ "measure raised", reader(function() error(CAUSE) end) },
	{ "close refused", reader(nil, function() return nil, CAUSE end) },
	{ "close raised", reader(nil, function() error(CAUSE) end) },
}

helpers.describe("KC ledger end-of-file proof on restart", function()
	helpers.it("refuses to start, credits nothing and keeps its cursor until the end is known", function()
		for _, refusal in ipairs(REFUSALS) do
			with_bridge(function(ctx)
				helpers.assert_eq(ctx.init(), true)
				ctx.append("a")
				ctx.watcher_callback()
				helpers.assert_eq(ctx.bridge.stop(), true)
				ctx.append("b")
				ctx.forget()
				refusals.with_open("r", refusal[2], function()
					helpers.assert_eq(ctx.bridge.start(), false, refusal[1])
				end)
				helpers.assert_eq(#ctx.watchers, 1, refusal[1] .. ": no watcher may be armed")
				helpers.assert_eq(ctx.bridge.get_stats().offset, 2, refusal[1])
				helpers.assert_eq(ctx.logged("error: "), 1, refusal[1])
				helpers.assert_eq(ctx.logged(CAUSE), 1, refusal[1])

				helpers.assert_eq(ctx.bridge.start(), true, refusal[1])
				ctx.append("c")
				ctx.watcher_callback()
				helpers.assert_eq(ctx.rows, { 0, 8 }, refusal[1] .. ": the key typed while stopped is not counted")
			end)
		end
	end)

	helpers.it("reports how many bytes a restart skipped, and only when it skipped some", function()
		with_bridge(function(ctx)
			ctx.append("a")
			helpers.assert_eq(ctx.init(), true)
			ctx.bridge.stop()
			ctx.forget()
			helpers.assert_eq(ctx.bridge.start(), true)
			helpers.assert_eq(ctx.logged("info: "), 0)
			ctx.bridge.stop()
			ctx.append("U:a")
			helpers.assert_eq(ctx.bridge.start(), true)
			helpers.assert_eq(ctx.logged("info: "), 1)
			helpers.assert_eq(ctx.logged("Skipping 4 byte(s)"), 1)
		end)
	end)
end)

helpers.describe("KC ledger end-of-file proof at the first start", function()
	helpers.it("warns with the cause, then reads the new ledger from its first byte", function()
		for _, refusal in ipairs(REFUSALS) do
			with_bridge(function(ctx)
				refusals.with_open("r", refusal[2], function() helpers.assert_eq(ctx.init(), true, refusal[1]) end)
				helpers.assert_eq(ctx.logged("warn: "), 1, refusal[1])
				helpers.assert_eq(ctx.logged(CAUSE), 1, refusal[1])
				ctx.append("a")
				ctx.append("b")
				ctx.watcher_callback()
				helpers.assert_eq(ctx.rows, { 0, 1 }, refusal[1])
			end)
		end
	end)

	helpers.it("proves the end again when it starts on an unproven cursor", function()
		with_bridge(function(ctx)
			ctx.append("a")
			refusals.with_open("r", REFUSALS[1][2], ctx.init)
			helpers.assert_eq(ctx.bridge.start(), true)
			ctx.append("b")
			ctx.watcher_callback()
			helpers.assert_eq(ctx.rows, { 1 }, "the keys of an earlier session are not counted again")
		end)
	end)

	helpers.it("does not touch the ledger when started before it was initialized", function()
		with_bridge(function(ctx)
			ctx.append("a")
			helpers.assert_eq(ctx.bridge.start(), false)
			helpers.assert_eq(ctx.bridge.get_stats().offset, 0)
			helpers.assert_eq(#ctx.watchers, 0)
		end)
	end)
end)
