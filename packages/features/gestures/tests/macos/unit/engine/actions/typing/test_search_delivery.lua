--- tests/unit/gestures/engine/actions/typing/test_search_delivery.lua

--- ==============================================================================
--- MODULE: Web Search Delivery
--- DESCRIPTION:
--- A search copies the selection, leaves it time to reach the clipboard, opens
--- the page and gives the user's clipboard back, whatever the order in which the
--- copy, its settling time and the end of its transaction arrive.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.gestures.search_world")
local it = World.it

local URL = "https://example.test/?q=selected%20words"

helpers.describe("a web search", function()
	it("copies the selection, opens the page and restores the clipboard", function(w)
		helpers.assert_eq(w.search(), true)
		helpers.assert_eq(#w.calls.keys, 1)
		local copy = w.calls.keys[1]
		helpers.assert_eq({ copy.mods, copy.key, copy.delay }, { { "cmd" }, "c", 0 })
		helpers.assert_true(copy.tx == w.tx and w.tx.sealed)
		helpers.assert_eq({ w.tx.owner, w.tx.effect }, { "gestures.search.copy", "action" })
		helpers.assert_eq(w.armed()[1].delay, World.SETTLE)
		w.dispatched()
		w.complete()
		helpers.assert_eq({ w.reads, #w.urls, #w.timers }, { 0, 0, 1 }, "the copy has time to settle")
		w.fire()
		helpers.assert_eq(w.urls, { URL })
		w.expect_restored()
		helpers.assert_eq({ w.clears, w.writes, w.reads }, { 1, 1, 1 })
		w.expect_silent()
		w.expect_healthy()
	end)

	it("restores an empty clipboard as empty", function(w)
		w.board, w.original = {}, {}
		w.copied()
		w.fire()
		helpers.assert_eq(w.urls, { URL })
		helpers.assert_eq({ w.clears, w.writes }, { 2, 0 })
		w.expect_healthy()
	end)

	it("does not keep the user's clipboard in memory once it is restored", function(w)
		w.copied()
		w.fire()
		collectgarbage()
		collectgarbage()
		helpers.assert_nil(w.snapshot[1])
	end)

	it("waits the configured settling time", function(w)
		package.loaded["core.timing.engine.timings"] = {
			sec = function(group, key)
				return group == "debounce" and key == "clipboard_copy_settle_ms" and 0.35 or 9
			end,
		}
		package.loaded["gestures.engine.actions"] = nil
		w.actions = require("gestures.engine.actions")
		w.actions.init({ action_params = { ["tap_3__search_web"] = "https://example.test/?q=%s" } })
		w.search()
		helpers.assert_eq(w.armed()[1].delay, 0.35)
	end)

	for _, template in ipairs({ "", "https://example.test/", "ftp://example.test/%s" }) do
		it("does nothing when its page is '" .. template .. "'", function(w)
			package.loaded["gestures.engine.actions"] = nil
			w.actions = require("gestures.engine.actions")
			w.actions.init({ action_params = { ["tap_3__search_web"] = template } })
			helpers.assert_nil(w.search())
			helpers.assert_eq({ w.clears, #w.calls.keys, #w.timers }, { 0, 0, 0 })
		end)
	end
end)

helpers.describe("the copy of a search that waits in the queue", function()
	it("is read a full settling time after it leaves it", function(w)
		w.search()
		w.fire()
		helpers.assert_eq({ w.reads, #w.armed() }, { 0, 0 }, "there is no copy to read yet")
		w.now = w.now + 700
		w.dispatched()
		helpers.assert_eq(w.armed()[1].delay, World.SETTLE)
		w.complete()
		helpers.assert_eq({ w.reads, #w.timers }, { 0, 2 }, "the end of the transaction does not hurry the reading")
		w.fire()
		helpers.assert_eq(w.urls, { URL })
		w.expect_healthy()
	end)

	it("only waits what is left when it leaves during the settling time", function(w)
		w.search()
		local first = w.armed()[1]
		w.now = 50000000
		w.dispatched()
		helpers.assert_true(w.armed()[1] == first and #w.timers == 1, "the first timer is kept")
		w.complete()
		w.fire()
		helpers.assert_eq(w.reads, 0)
		helpers.assert_eq(w.armed()[1].delay, 0.05)
		local function fire_at(now)
			local timer = w.armed()[1]
			w.now, timer.armed = now, false
			timer.callback()
		end
		fire_at(249999999)
		helpers.assert_eq(w.reads, 0, "one nanosecond early is early")
		helpers.assert_eq(w.armed()[1].delay, 1e-9)
		fire_at(250000000)
		helpers.assert_eq({ w.reads, w.urls[1], #w.timers }, { 1, URL, 3 })
		w.expect_restored()
	end)

	it("is not read before its transaction ends", function(w)
		w.search()
		w.dispatched()
		w.fire()
		helpers.assert_eq({ w.reads, #w.armed() }, { 0, 0 })
		w.complete()
		helpers.assert_eq({ w.reads, w.urls[1] }, { 1, URL })
		w.expect_healthy()
	end)

	it("is read by its timer, not by a transaction that ends late", function(w)
		w.search()
		w.dispatched()
		w.now = 200000000
		w.complete()
		helpers.assert_eq(w.reads, 0)
		w.fire()
		helpers.assert_eq(w.urls, { URL })
	end)

	it("is not taken for sent when the broker reports another state", function(w)
		w.search()
		w.dispatched("queued")
		w.fire()
		helpers.assert_eq({ w.reads, #w.armed() }, { 0, 0 })
		w.dispatched()
		w.complete()
		w.fire()
		helpers.assert_eq(w.urls, { URL })
	end)
end)

helpers.describe("the right of a search to send its copy", function()
	local function rights(tx) return { tx.publication.current(), tx.publication.cached() } end

	it("lasts from the gesture to the reading", function(w)
		w.search()
		helpers.assert_eq(rights(w.tx), { true, true })
		w.dispatched()
		w.complete()
		local during
		w.on.read = function() during = rights(w.tx) end
		w.fire()
		helpers.assert_eq(during, { false, false }, "a copy already taken is not sent again")
		helpers.assert_eq(rights(w.tx), { false, false })
	end)

	it("stops as soon as the feature is paused", function(w)
		w.search()
		w.close_admission()
		helpers.assert_eq(rights(w.tx), { false, false })
	end)

	it("does not come back with the feature after the search was given up", function(w)
		w.cancel_settles = false
		w.on.emit = function() w.close_admission() end
		helpers.assert_eq(w.search(), false)
		w.close_admission(false)
		helpers.assert_eq(rights(w.tx), { false, false })
		w.complete("cancelled")
		w.cancel_settles = true
		w.expect_healthy()
	end)

	it("does not come back after the copy failed", function(w)
		w.refuse_writes("false")
		w.search()
		w.dispatched()
		w.stop_mode = "false"
		local capture = w.armed()[1]
		w.complete("failed")
		helpers.assert_eq(rights(w.tx), { false, false })
		w.fire(capture)
		helpers.assert_eq({ w.reads, #w.urls }, { 0, 0 }, "its timer opens nothing either")
	end)

	it("is not lent to the search that follows", function(w)
		w.search()
		local first = w.tx
		helpers.assert_true(w.pause())
		helpers.assert_true(w.resume())
		w.search()
		helpers.assert_eq(rights(first), { false, false })
		helpers.assert_eq(rights(w.tx), { true, true })
	end)
end)

helpers.describe("two gestures at once", function()
	it("make one search, and the log says why", function(w)
		helpers.assert_eq(w.search(), true)
		helpers.assert_nil(w.search())
		w.expect_log("debug", "ignored while another capture owns the clipboard")
		helpers.assert_eq({ w.clears, #w.calls.keys }, { 1, 1 })
		helpers.assert_eq(w.search(World.SHORTCUT), false)
		w.expect_log("debug", "refused while sibling parent 'gestures' owns clipboard recovery")
		helpers.assert_eq({ w.clears, #w.calls.keys }, { 1, 1 })
	end)

	for _, step in ipairs({ "clear", "emit", "write" }) do
		it("leave the clipboard alone when the second comes during its " .. step, function(w)
			local second = "not asked"
			w.on[step] = function() second = w.search() end
			w.copied()
			w.fire()
			helpers.assert_eq(second, false)
			w.expect_silent()
			helpers.assert_eq({ #w.calls.keys, #w.urls }, { 1, 1 })
			w.expect_restored()
		end)
	end

	it("of two features make one search too", function(w)
		helpers.assert_eq(w.search(World.SHORTCUT), true)
		helpers.assert_eq(w.search(), false)
		w.expect_log("debug", "sibling parent 'shortcut_bindings'")
	end)
end)

helpers.describe("the clipboard lent to a search", function()
	it("is announced to the other features while it lasts", function(w)
		local Borrowers = require("clipboard.borrowers")
		helpers.assert_nil(Borrowers.foreign_holder("text"))
		w.copied()
		helpers.assert_eq(Borrowers.foreign_holder("text"), "search")
		w.fire()
		helpers.assert_nil(Borrowers.foreign_holder("text"))
	end)

	it("is not taken from another feature", function(w)
		local held = true
		require("clipboard.borrowers").register("text", function() return held end)
		helpers.assert_eq(w.search(), false)
		w.expect_log("info", "search_web ignored while text borrows the clipboard")
		helpers.assert_eq({ w.clears, #w.calls.keys }, { 0, 0 })
		held = false
		w.expect_healthy()
	end)
end)
