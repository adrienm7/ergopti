--- tests/unit/metrics/ui/test_purge_page.lua

--- ==============================================================================
--- MODULE: The Typing Dashboard Over A Purge (Linux)
--- DESCRIPTION:
--- A purge of the history can land while the page is being served: the
--- hotstring ranking is counted one page of rows per turn, and a file of the
--- purged data can refuse to go once the purge is recorded. In both the page
--- must end on what the store holds, never on what the user deleted.
--- ==============================================================================

local H = require("tests.helpers")

local restore = H.keep_loaded({ "metrics.ui.metrics_typing.bridge" })

--- A bridge over a recording page and a keystats with no write under way.
--- @param keystats table Further methods of the keystats.
--- @return table world { ask(message), pushed, turn() }
local function world(keystats)
	local pushed, deferred = {}, {}
	keystats.get_flush_status = function()
		return { phase = "idle", pending = false, has_debt = false, read_safe = true, committed = true,
			stopping = false, generation = 1 }
	end
	keystats.is_flush_pending = function() return false end
	keystats.has_flush_debt = function() return false end
	keystats.when_flush_settled = function() return true end
	local bridge = H.load_module("metrics.ui.metrics_typing.bridge")
	bridge._reset()
	bridge._defer = function(run) deferred[#deferred + 1] = run return true end
	local state = { keystats = keystats, webview_manager = {
		page_current = function() return true end,
		eval_js = function(_, js) pushed[#pushed + 1] = js return true end,
	} }
	return {
		pushed = pushed,
		ask = function(message)
			return bridge.on_message(message, state, { app_name = "metrics_typing", epoch = 1 })
		end,
		turn = function() table.remove(deferred, 1)() end,
		waiting = function() return #deferred end,
	}
end

H.describe("a purge while the dashboard is served (Linux)", function()

	H.it("counts the hotstring ranking again from the start (purge-ranking)", function()
		local purges, stored = 0, { "purged", "purged", "purged" }
		local W = world({
			purge_generation = function() return purges end,
			open_hotstring_usage = function()
				local seen, next_row = {}, 1
				return {
					step = function()
						if stored[next_row] then seen[#seen + 1] = stored[next_row] end
						next_row = next_row + 1
						return stored[next_row] ~= nil
					end,
					usage = function() return { rows = seen, unreadable = 0, locked = false, incomplete = false } end,
				}
			end,
		})
		W.ask({ action = "hotstring_usage", request_id = 4 })
		purges, stored = purges + 1, { "kept", "kept" }
		while W.waiting() > 0 do W.turn() end
		H.assert_eq(#W.pushed, 1, "one answer")
		H.assert_nil(W.pushed[1]:find("purged", 1, true), "no row read before the purge is answered")
		H.assert_contains(W.pushed[1], '["kept","kept"]')
	end)

	H.it("rebuilds the page of a recorded purge even when a file stayed (purge-file-left)", function()
		for _, recorded in ipairs({ true, false }) do
			local complete = nil
			local W = world({ request_metrics_maintenance = function(_, done) complete = done return true end })
			W.ask({ action = "metrics_purge", maintenance_id = 7 })
			complete(false, nil, recorded)
			H.assert_contains(W.pushed[1], "window.complete_metrics_maintenance.apply(null,[7,false")
			H.assert_eq(W.pushed[1]:find('"recorded"', 1, true) ~= nil, recorded,
				"a recorded purge is told apart from one that changed nothing")
			local asked = false
			for _, js in ipairs(W.pushed) do
				if js:find("window.request_cache_reset.apply", 1, true) then asked = true end
			end
			H.assert_eq(asked, recorded, "the page drops its figures exactly when the purge is recorded")
		end
	end)

end)

restore()
