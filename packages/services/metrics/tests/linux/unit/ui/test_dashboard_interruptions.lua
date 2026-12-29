--- tests/unit/metrics/ui/test_dashboard_interruptions.lua

--- ==============================================================================
--- MODULE: Typing Dashboard Work That Is Overtaken (Linux)
--- DESCRIPTION:
--- A refresh or a hotstring count that a newer request, a closed page or a
--- write overtakes: it ends there, the page gets the newer answer alone, and
--- the log names the refresh that was dropped.
--- ==============================================================================

local H = require("tests.helpers")
local Dashboard = require("tests.support.metrics.dashboard_world")

local function typing(keystats, body)
	Dashboard.with({ app = "metrics_typing", keystats = keystats }, body)
end

--- The bridge's channels as the page's world had set them, after a reset.
local function reset(bridge)
	local defer, legend = bridge._defer, bridge._legend
	bridge._reset()
	bridge._defer, bridge._legend = defer, legend
end

H.describe("typing dashboard refresh that is overtaken", function()
	--- The numbers of the refreshes the log says were dropped, in order.
	local function dropped(lines)
		local out = {}
		for _, line in ipairs(lines) do
			local number = line.text:match("superseded dashboard refresh %(generation (%-?%d+)%)")
			if number then out[#out + 1] = tonumber(number) end
		end
		return out
	end

	H.it("leaves the page one refresh, and the log names the others (typing-overtaken)", function()
		typing({ clear_cache = function() return true end }, function(W, bridge, lines)
			W.ask("ready")
			W.ask("ready")
			W.ask("ready")
			W.ask({ action = "clear_cache", reset_id = 1 })
			W.ask("ready")
			W.ask("ready")
			H.assert_eq(#W.deferred, 4)
			for _ = 1, 4 do W.turn() end
			H.assert_eq(#W.page(), 1)
			H.assert_eq(dropped(lines), { 1, 2, 4 }, "the Reset counts as the third")
			reset(bridge)
			for _ = 1, 3 do W.ask("ready") end
			W.turn()
			H.assert_eq(dropped(lines), { 1, 2, 4, 1 }, "counted from one again")
		end)
	end)

	H.it("a refresh caught by a write gives way to the page's next poll (typing-refresh-write)", function()
		typing(nil, function(W)
			local keystats, readings = W.state.keystats, nil
			local status = keystats.get_flush_status
			keystats.get_flush_status = function()
				if readings then
					readings = readings + 1
					-- The write starts between the refresh's check and its reading
					if readings == 2 then W.writing = true end
				end
				return status()
			end
			W.ask("ready")
			W.ask("ready")
			readings = 0
			W.turn()
			H.assert_eq({ W.writing, #W.waiting, #W.page() }, { true, 1, 0 })
			W.ask("refresh")
			W.settle()
			local page = W.page()
			H.assert_eq(#page, 1, "one answer, not the old refresh and the poll")
			H.assert_nil(page[1].reply._prefetch_data.historical)
		end)
	end)

	H.it("answers through the page again once its channels are restored (typing-reset-push)", function()
		typing(nil, function(W, bridge)
			local diverted = 0
			bridge._push = function() diverted = diverted + 1; return true end
			reset(bridge)
			W.writing = true
			W.ask("refresh")
			W.settle()
			H.assert_eq({ diverted, #W.page() }, { 0, 1 })
		end)
	end)
end)

H.describe("typing dashboard hotstring count that is overtaken", function()
	for name, interrupt in pairs({
		closed = function(W, bridge) bridge.on_window_closed(1); W.epoch = 2 end,
		reset = function(_, bridge) reset(bridge) end,
	}) do
		H.it("never costs the next count its answer (typing-count-" .. name .. ")", function()
			local counted = 0
			typing({ purge_generation = function() return 0 end, open_hotstring_usage = function()
				local left = 2
				return {
					step = function() left, counted = left - 1, counted + 1; return left > 0 end,
					usage = function() return { rows = {} } end,
				}
			end }, function(W, bridge)
				W.ask({ action = "hotstring_usage", request_id = 1 })
				H.assert_eq({ counted, #W.deferred }, { 1, 1 })
				interrupt(W, bridge)
				W.writing = true
				W.ask({ action = "hotstring_usage", request_id = 2 })
				W.turn()
				W.settle()
				H.assert_eq({ counted, #W.deferred }, { 2, 1 }, "the old count reads nothing more")
				W.turn()
				local page = W.page()
				H.assert_eq(#page, 1)
				H.assert_eq({ page[1].call, page[1].args[2] }, { "receive_hotstring_usage", 2 })
			end)
		end)
	end
end)
