--- tests/unit/metrics/ui/test_typing_dashboard_actions.lua

--- ==============================================================================
--- MODULE: Typing Dashboard Range, Reset And Usage (Linux)
--- DESCRIPTION:
--- What the typing dashboard page receives for a date range, for its Reset
--- button and for the hotstring ranking, and what the log says when one fails.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Dashboard = require("tests.support.metrics.dashboard_world")

local function typing(keystats, body)
	Dashboard.with({ app = "metrics_typing", keystats = keystats }, body)
end

local RANGE = { action = "range", request_id = 3, start_date = "2026-01-01", end_date = "2026-01-31",
	apps = { "kate" } }

H.describe("typing dashboard date range", function()
	H.it("answers the asked dates and applications with the page's own id (typing-range)", function()
		local asked
		typing({ get_range_payload = function(from, to, apps)
			asked = { from, to, apps }
			return { historical = { w = 9 }, today = {} }
		end, get_dashboard_payload = function(options)
			H.assert_eq(options.include_prefetch, false, "the history is not read again")
			return { metrics_manifest = { m = 1 }, metrics_manifest_incomplete = false,
				driver_meta = { os = "linux" }, include = options.include_prefetch }
		end }, function(W)
			local reply = W.ask(RANGE)
			H.assert_eq(asked, { "2026-01-01", "2026-01-31", { "kate" } })
			H.assert_eq(reply._prefetch_data.historical.w, 9)
			H.assert_eq(reply.range_request_id, 3)
			H.assert_eq(reply.metrics_manifest.m, 1)
			H.assert_eq(reply.driver_meta.os, "linux")
			H.assert_eq(reply.app_icons, {})
			H.assert_eq(reply.metrics_manifest_incomplete, false)
			H.assert_eq(reply.keycode_layout, {})
		end)
	end)

	H.it("a range asked as plain text reads nothing (typing-range-text)", function()
		local read = 0
		typing({ get_range_payload = function() read = read + 1; return {} end }, function(W)
			H.assert_nil(W.ask("range"))
			H.assert_eq(read, 0)
		end)
	end)

	H.it("a partial range is named in the log (typing-range-partial)", function()
		typing({ get_range_payload = function() return { incomplete = true } end }, function(W, _, lines)
			H.assert_true(W.ask(RANGE) ~= nil)
			H.assert_contains(World.said(lines, "warn"), "history read incomplete")
		end)
	end)

	for _, case in ipairs({
		{ "the range read failed", { get_range_payload = function() return nil end } },
		{ "the dashboard read failed", { get_range_payload = function() return {} end,
			get_dashboard_payload = function() return nil end } },
		{ "no range reader", { get_range_payload = false }, "no get_range_payload" },
	}) do
		H.it("ends the page's loader when " .. case[1] .. " (typing-range-failed)", function()
			typing(case[2], function(W, _, lines)
				H.assert_nil(W.ask(RANGE))
				local page = W.page()
				H.assert_eq(#page, 1)
				H.assert_eq(page[1].call, "complete_range_request")
				H.assert_eq(page[1].args, { 3, "failed" })
				H.assert_contains(World.said(lines, "warn"), "#3 refused: " .. case[1])
				if case[3] then H.assert_contains(World.said(lines, "error"), case[3]) end
			end)
		end)
	end

	H.it("a failed range without an id is only logged (typing-range-anonymous)", function()
		typing({ get_range_payload = function() return nil end }, function(W)
			H.assert_nil(W.ask({ action = "range" }))
			H.assert_eq(#W.scripts, 0)
		end)
	end)

	H.it("a range read after the page closed is dropped in silence (typing-range-closed)", function()
		local world
		typing({ get_range_payload = function() world.epoch = 2; return nil end }, function(W, _, lines)
			world = W
			H.assert_nil(W.ask(RANGE, 1))
			H.assert_eq(#W.scripts, 0)
			H.assert_eq(World.said(lines, "warn"), "")
		end)
	end)
end)

H.describe("typing dashboard reset", function()
	local function reset(id) return { action = "clear_cache", reset_id = id } end

	H.it("answers the rebuilt dashboard with the outcome (typing-reset)", function()
		local cleared = 0
		typing({ clear_cache = function() cleared = cleared + 1; return true end }, function(W, _, lines)
			local reply = W.ask(reset(1))
			H.assert_eq({ reply.reset_id, reply.cleared }, { 1, true })
			H.assert_eq(reply._prefetch_data.historical.n, 1)
			H.assert_eq(cleared, 1)
			H.assert_contains(World.said(lines, "info"), "caches cleared by user reset")
			H.assert_eq(W.ask("ready")._prefetch_data.historical.n, 1, "the rebuilt payload is kept")
		end)
	end)

	for _, case in ipairs({
		{ "are refused during a write", function() return false end, "refused while it flushes" },
		{ "raise", function() error("disk gone") end, "disk gone" },
		{ "cannot be cleared", false, "no clear_cache" },
	}) do
		H.it("says the reset failed when the caches " .. case[1] .. " (typing-reset-failed)", function()
			typing({ clear_cache = case[2] }, function(W, _, lines)
				local reply = W.ask(reset(2))
				H.assert_eq({ reply.reset_id, reply.cleared }, { 2, false })
				H.assert_contains(World.said(lines, "error"), case[3])
				W.ask("ready")
				H.assert_eq(#W.deferred, 0, "a failed reset keeps nothing")
			end)
		end)
	end

	H.it("a rebuild that fails still ends the reset (typing-reset-unreadable)", function()
		typing({ clear_cache = function() return true end,
			get_dashboard_payload = function() return nil end }, function(W)
			H.assert_nil(W.ask(reset(4)))
			local page = W.page()
			H.assert_eq(page[1].call, "complete_cache_reset")
			H.assert_eq(page[1].args, { 4, true })
		end)
	end)

	H.it("a reset without a whole positive id clears nothing (typing-reset-id)", function()
		local cleared = 0
		typing({ clear_cache = function() cleared = cleared + 1; return true end }, function(W, _, lines)
			for _, id in ipairs({ 0, -2, 2.5, "1", false }) do H.assert_nil(W.ask(reset(id or nil))) end
			H.assert_eq(cleared, 0)
			H.assert_contains(World.said(lines, "error"), "without a valid reset id")
		end)
	end)

	H.it("cancels a refresh queued before it (typing-reset-refresh)", function()
		typing({ clear_cache = function() return true end }, function(W)
			W.ask("ready")
			W.ask("ready")
			W.ask(reset(1))
			local reads = #W.reads
			W.turn()
			H.assert_eq(#W.reads, reads)
		end)
	end)

	H.it("a page closed during the reset gets nothing (typing-reset-closed)", function()
		local world
		typing({ clear_cache = function() world.epoch = 2; return true end }, function(W)
			world = W
			H.assert_nil(W.ask(reset(1), 1))
			H.assert_eq(#W.reads, 0)
		end)
	end)
end)

--- A ranking read in `pages` turns that remembers what it was asked.
local function ranking(spec)
	return {
		purge_generation = function() return 0 end,
		open_hotstring_usage = function(from, to, apps)
			spec.asked = { from, to, apps }
			local left = spec.pages
			return {
				step = function() left = left - 1; return left > 0 end,
				usage = function() return { rows = { "r" } } end,
			}
		end,
	}
end

H.describe("typing dashboard hotstring ranking", function()
	local function usage(id)
		return { action = "hotstring_usage", request_id = id, start_date = "a", end_date = "b", apps = { "x" } }
	end

	H.it("counts one page per daemon turn and answers the request (usage-pages)", function()
		local spec = { pages = 3 }
		typing(ranking(spec), function(W)
			H.assert_nil(W.ask(usage(1)))
			H.assert_eq(spec.asked, { "a", "b", { "x" } })
			H.assert_eq(W.deferred[1].delay, 0)
			W.turn()
			H.assert_eq(#W.scripts, 0)
			W.turn()
			local page = W.page()
			H.assert_eq(page[1].call, "receive_hotstring_usage")
			H.assert_eq(page[1].args, { { rows = { "r" } }, 1 })
			H.assert_eq(#W.deferred, 0)
		end)
	end)

	H.it("a newer request or a closed window stops the older one (usage-superseded)", function()
		typing(ranking({ pages = 3 }), function(W, bridge)
			W.ask(usage(1))
			W.ask(usage(2))
			W.turn()
			H.assert_eq(#W.deferred, 1, "the first request reads no further")
			bridge.on_window_closed(1)
			W.turn()
			H.assert_eq(#W.deferred, 0)
			H.assert_eq(#W.scripts, 0)
		end)
	end)

	H.it("an unreadable ranking is answered as unavailable (usage-failed)", function()
		typing({ purge_generation = function() return 0 end,
			open_hotstring_usage = function() return nil, "locked" end }, function(W, _, lines)
			W.ask(usage(5))
			H.assert_eq(W.page()[1].args, { false, 5 })
			H.assert_contains(World.said(lines, "error"), "Hotstring usage read failed")
		end)
	end)

	H.it("answers unavailable when the next page cannot be queued (usage-queue)", function()
		typing(ranking({ pages = 2 }), function(W, bridge)
			bridge._defer = function() return false end
			W.ask(usage(6))
			H.assert_eq(W.page()[1].args, { false, 6 })
		end)
	end)

	H.it("a request without a whole positive id is ignored (usage-id)", function()
		local spec = { pages = 1 }
		typing(ranking(spec), function(W, _, lines)
			for _, id in ipairs({ 0, -1, 1.5, "2", false }) do W.ask(usage(id or nil)) end
			H.assert_nil(spec.asked)
			H.assert_contains(World.said(lines, "error"), "without a valid owner id")
			W.ask(usage(1))
			H.assert_eq(W.page()[1].args[2], 1)
		end)
	end)
end)

H.describe("typing dashboard cancellations", function()
	local function usage(id) return { action = "hotstring_usage", request_id = id } end

	H.it("a closed window gets nothing that waited for the write (typing-close)", function()
		local opened = 0
		typing({ purge_generation = function() return 0 end,
			open_hotstring_usage = function() opened = opened + 1; return nil, "x" end }, function(W, bridge)
			W.writing = true
			W.ask("ready")
			W.ask(usage(1))
			bridge.on_window_closed(1)
			W.settle()
			H.assert_eq(#W.reads, 0)
			H.assert_eq(opened, 0)
			H.assert_eq(#W.scripts, 0)
		end)
	end)

	H.it("a test reset cancels what waits and what is being counted (typing-test-reset)", function()
		local opened, steps = 0, 0
		typing({ purge_generation = function() return 0 end, open_hotstring_usage = function()
			opened = opened + 1
			return { step = function() steps = steps + 1; return true end, usage = function() return {} end }
		end }, function(W, bridge)
			W.writing = true
			W.ask("ready")
			W.ask(usage(1))
			bridge._reset()
			W.settle()
			H.assert_eq({ #W.reads, opened, #W.scripts }, { 0, 0, 0 })
			bridge._defer = function(run) W.deferred[#W.deferred + 1] = { run = run }; return true end
			W.ask(usage(2))
			bridge._defer = function(run) W.deferred[#W.deferred + 1] = { run = run }; return true end
			bridge._reset()
			W.turn()
			H.assert_eq(steps, 1, "no further page of rows is counted")
		end)
	end)

	H.it("a test reset forgets the kept payload, the partial notice and the stubs (typing-reset-state)", function()
		local partial = true
		World.with({ ["core.events.loop"] = { defer = function() error("default channel reached") end } }, {}, function()
			typing({ get_dashboard_payload = function()
				return { metrics_manifest = {}, metrics_manifest_incomplete = partial }
			end }, function(W, bridge, lines)
				W.ask("ready")
				bridge._reset()
				partial = false
				W.ask("ready")
				H.assert_eq(World.said(lines, "info"), "", "no notice left over")
				bridge._reset()
				W.ask("ready")
				H.assert_eq(#W.deferred, 0, "nothing kept")
				H.assert_eq(World.said(lines, "error"), "")
				W.ask("ready")
				H.assert_contains(World.said(lines, "error"), "Dashboard request failed",
					"the daemon loop is used again, and it refuses here")
			end)
		end)
	end)
end)
