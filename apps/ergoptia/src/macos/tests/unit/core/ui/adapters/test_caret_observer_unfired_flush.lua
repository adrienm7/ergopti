--- tests/unit/core/ui/adapters/test_caret_observer_unfired_flush.lua

--- ==============================================================================
--- MODULE: Caret Observer Unfired Flush
--- DESCRIPTION:
--- Proves that a stop which cancels a pending caret move forgets its timer, so the
--- moves of the next field are still followed.
---
--- WHY:
--- A cancelled timer never fires. One still taken for the pending one makes every
--- later move wait for it, and the tooltip then stays where it was drawn.
--- ==============================================================================

local helpers = require("tests.helpers")

local OBSERVER = "core.ui.adapters.ax_caret_observer"

helpers.describe("caret observer: a stop with a move pending", function()
	helpers.it("lets the next field arm its own flush", function()
		helpers.with_stub_scope({ OBSERVER, "core.timing.engine.timings" }, function()
			package.loaded["core.timing.engine.timings"] = { ms = function() return 0 end }
			local armed, notify = 0, nil
			local native = { addWatcher = function() end, start = function() end, stop = function() return true end,
				isRunning = function() return true end, callback = function(_, fn) notify = fn end }
			_G.hs = {
				axuielement = { observer = { new = function() return native end } },
				timer = { absoluteTime = function() return 0 end,
					doAfter = function() armed = armed + 1; return { stop = function() end } end },
			}
			local watcher = require(OBSERVER)
			for field = 1, 2 do
				helpers.assert_eq(watcher.watch(field, {}, function() end), true)
				notify()
				helpers.assert_eq(armed, field)
				helpers.assert_eq(watcher.stop(), true)
			end
		end)
	end)
end)

return true
