--- tests/unit/metrics/ui/test_hotstring_usage_bridge.lua

--- ==============================================================================
--- MODULE: Hotstring Usage Bridge Tests (Linux)
--- DESCRIPTION:
--- The daemon answers the dashboard's hotstring ranking one page of rows per
--- event-loop turn, never during a flush, once, and to the latest request alone.
--- ==============================================================================

local H = require("tests.helpers")

local restore = H.keep_loaded({ "metrics.ui.metrics_typing.bridge" })

--- @param flushing boolean Whether the store is being written.
--- @return table { B = bridge, K = keystats, state, context, pushed = page calls }
local function fixture(flushing)
	local pushed, K = {}, {}
	K.get_flush_status = function()
		return { phase = flushing and "writing" or "idle", pending = flushing, has_debt = false, read_safe = not flushing,
			committed = true, stopping = false, generation = 1 }
	end
	K.is_flush_pending = function() return flushing end
	K.has_flush_debt = function() return false end
	K.purge_generation = function() return 0 end
	K.when_flush_settled = function() return true end
	local B = H.load_module("metrics.ui.metrics_typing.bridge")
	B._reset()
	return { B = B, K = K, pushed = pushed, context = { app_name = "metrics_typing", epoch = 1 }, state = {
		keystats = K,
		webview_manager = {
			page_current = function(_, epoch) return epoch == 1 end,
			eval_js = function(_, js) pushed[#pushed + 1] = js return true end,
		},
	} }
end

H.describe("hotstring usage bridge", function()
	--- A dashboard whose store holds `pages` pages of hotstrings.
	local function harness(pages)
		local F, deferred = fixture(false), {}
		F.B._defer = function(run) deferred[#deferred + 1] = run return true end
		F.asked, F.steps = {}, 0
		F.K.open_hotstring_usage = function(first, last, apps)
			F.asked[#F.asked + 1] = { first, last, apps }
			local left = pages
			return {
				step = function() F.steps, left = F.steps + 1, left - 1; return left > 0 end,
				usage = function() return { rows = {}, unreadable = 3, locked = true, incomplete = false } end,
			}
		end
		F.next_turn = function() table.remove(deferred, 1)() end
		F.ask = function(id)
			return F.B.on_message({ action = "hotstring_usage", request_id = id, start_date = "2026-01-01",
				end_date = "2026-01-31", apps = { "editor" } }, F.state, F.context)
		end
		return F
	end

	H.it("(hotstring-ranking) reads one page per turn and answers the page once", function()
		local F = harness(2)
		H.assert_nil(F.ask(5))
		H.assert_eq(F.asked, { { "2026-01-01", "2026-01-31", { "editor" } } })
		H.assert_eq(F.steps, 1, "the daemon serves the keyboard before the next page")
		H.assert_eq(#F.pushed, 0)
		F.next_turn()
		H.assert_eq(#F.pushed, 1)
		H.assert_contains(F.pushed[1], "window.receive_hotstring_usage.apply(null,[")
		H.assert_contains(F.pushed[1], '"unreadable":3')
		H.assert_contains(F.pushed[1], ",5])")
	end)

	H.it("(hotstring-ranking) waits for a running flush, and a newer request stops an older one", function()
		local F = harness(2)
		F.ask(1)
		F.ask(2)
		H.assert_eq(F.steps, 2)
		F.next_turn()
		H.assert_eq(F.steps, 2, "the first request reads no further page")
		F.next_turn()
		H.assert_eq(#F.pushed, 1)
		H.assert_contains(F.pushed[1], ",2])")
		local G = fixture(true)
		G.K.open_hotstring_usage = function() error("read during a flush") end
		G.B.on_message({ action = "hotstring_usage", request_id = 1 }, G.state, G.context)
		H.assert_eq(#G.pushed, 0)
	end)

	H.it("(hotstring-ranking) a failed read answers the page with nothing", function()
		local F = harness(1)
		F.K.open_hotstring_usage = function() return nil, "no store" end
		F.ask(9)
		H.assert_contains(F.pushed[1], "[false,9]")
	end)
end)
restore()
