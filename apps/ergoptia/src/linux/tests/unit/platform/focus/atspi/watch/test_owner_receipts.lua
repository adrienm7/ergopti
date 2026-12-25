--- tests/unit/platform/focus/atspi/watch/test_owner_receipts.lua

--- ==============================================================================
--- MODULE: Focus Watch Owner Receipt Tests
--- DESCRIPTION:
--- What the daemon believes of the worker's frames: which ones it refuses, what
--- it tells its listener, and which caret and title belong to the field it holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Owner = require("tests.support.platform.atspi_watch.owner")
local AtspiFocus = require("platform.focus.atspi_focus")
local AtspiCaret = require("platform.focus.atspi_caret")
local LEASE_MS = require("core.timing.engine.timings").ms("privacy", "atspi_probe_timeout_ms")

local CARET = { x = 10, y = 20, w = 0, h = 14 }

--- An open watcher whose listener recorded only what follows.
local function opened(changes)
	local state = Owner.new(changes)
	state.listen()
	state.open()
	state.changes = {}
	return state
end

--- The caret the tooltip would be placed at.
local function placed() return AtspiCaret.cached(AtspiFocus.cached_snapshot()) end

helpers.describe("focus watch owner: frames it refuses", function()
	helpers.it("ends its worker on any frame out of order, of another time or of another request", function()
		for name, fields in pairs({
			skipped = { sequence = 4 }, repeated = { sequence = 2 }, fractional = { sequence = 3.5 }, spelled = { sequence = "3" },
			unnumbered = { sequence = false }, future = { at_ms = 5000.5 }, undated = { at_ms = false }, dated = { at_ms = "5000" },
			earlier = { at_ms = 4999 }, unasked = { request = 1 }, negative = { request = -1 }, halved = { request = -0.5 },
			requested = { request = "0" }, requestless = { request = false }, unknown_kind = { kind = "speech" }, kindless = { kind = false },
		}) do
			local state = opened()
			local logs = state.logged(function()
				state.send("heartbeat", fields)
				helpers.assert_eq(state.watch.pump(), false, name)
				helpers.assert_eq(state.watch.pump(), false, name .. ": and stays refused")
			end)
			helpers.assert_eq(logs.warn, 1, name .. ": the reason is logged once")
			helpers.assert_eq(state.cancels, 1, name .. ": the worker is ended")
			helpers.assert_nil(state.watch.snapshot(), name)
			helpers.assert_eq(state.watch.authority(), "unavailable", name)
			helpers.assert_eq(state.changes, { {} }, name .. ": the listener lost its field")
		end
	end)

	helpers.it("refuses a frame dated before the clock started, and one that is no table", function()
		for name, line in pairs({ dated = false, number = "5\n", text = "\"ready\"\n", empty = "\n" }) do
			local state = Owner.new()
			state.now = 0
			state.watch.start()
			state.chunks[1] = line or state.line("heartbeat", { at_ms = -1 })
			state.watch.pump()
			helpers.assert_eq(state.cancels, 1, name)
		end
	end)

	helpers.it("accepts the first instants of the clock and frames of one same instant", function()
		local state = Owner.new()
		state.now = 0
		state.open()
		state.send("heartbeat"); state.send("heartbeat")
		helpers.assert_eq(state.watch.pump(), true)
		helpers.assert_eq(state.watch.snapshot(), Owner.FIELD)
	end)

	helpers.it("refuses a fractional request and one below zero once requests were made", function()
		for _, request in ipairs({ 0.5, -1, 3 }) do
			local state = opened()
			state.watch.invalidate(); state.watch.invalidate()
			state.send("heartbeat", { request = request })
			state.watch.pump()
			helpers.assert_eq(state.cancels, 1, "request " .. request)
		end
	end)
end)

helpers.describe("focus watch owner: what its listener learns", function()
	helpers.it("tells a new field by its application, its path or its role, and nothing else", function()
		for name, change in pairs({ bus = { bus = ":1.8" }, path = { path = "/field/two" }, role = { role = 40 } }) do
			local state = opened()
			state.send("snapshot")
			state.watch.pump()
			helpers.assert_eq(state.changes, {}, "the same field again is no news")
			state.send("snapshot", change)
			state.watch.pump()
			local expected = { role = change.role or 61, bus = change.bus or ":1.7", path = change.path or "/field/one" }
			helpers.assert_eq(state.changes, { { snapshot = expected } }, name)
			helpers.assert_eq(state.watch.snapshot(), expected, name)
			helpers.assert_eq(AtspiFocus.cached_snapshot().native_object_path, expected.path, "the shared receipt follows")
		end
	end)

	helpers.it("tells a withdrawn field once", function()
		local state = opened()
		state.send("unknown"); state.send("unknown")
		helpers.assert_eq(state.watch.pump(), true, "the worker is well, its field is not known")
		helpers.assert_eq(state.changes, { {} })
		helpers.assert_nil(AtspiFocus.cached_snapshot())
		helpers.assert_nil(state.watch.snapshot())
	end)

	helpers.it("takes one listener, before it starts", function()
		local state = Owner.new()
		helpers.assert_eq(pcall(state.watch.on_change, "listener"), false, "a listener is a function")
		state.listen()
		local ok, reason = pcall(state.watch.on_change, print)
		helpers.assert_eq(ok, false, "a second one")
		helpers.assert_true(tostring(reason):find("listener", 1, true) ~= nil)
		local started = Owner.new()
		started.watch.start()
		helpers.assert_eq(pcall(started.watch.on_change, print), false, "a late one")
	end)

	helpers.it("gives copies a caller cannot change", function()
		local state = opened()
		state.watch.snapshot().role = 40
		helpers.assert_eq(state.watch.snapshot(), Owner.FIELD)
	end)
end)

helpers.describe("focus watch owner: titles and sessions", function()
	helpers.it("tells the title with the field it belongs to", function()
		local state = opened()
		state.send("title", { title = "* Document", bus = ":1.7", path = "/field/one", role = 61 })
		helpers.assert_eq(state.watch.pump(), true)
		helpers.assert_eq(state.changes, { { snapshot = Owner.FIELD, title = "* Document" } })
	end)

	helpers.it("withdraws its field on the title of another one", function()
		for name, other in pairs({ bus = { ":1.8", "/field/one" }, path = { ":1.7", "/field/two" } }) do
			local state = opened()
			state.send("title", { title = "Mail", bus = other[1], path = other[2] })
			state.watch.pump()
			helpers.assert_eq(state.changes, { {} }, name)
			helpers.assert_nil(state.watch.snapshot(), name)
			state.send("title", { title = "Mail", bus = other[1], path = other[2] })
			helpers.assert_eq(state.watch.pump(), true)
			helpers.assert_eq(#state.changes, 1, "a title without a field says nothing")
		end
	end)

	helpers.it("needs no listener", function()
		local state = Owner.new()
		state.open()
		state.send("title", { title = "Mail", bus = ":1.7", path = "/field/one" })
		state.send("unknown")
		helpers.assert_eq(state.watch.pump(), true)
	end)

	helpers.it("tells the end of a session, or does without a listener for it", function()
		local state = opened()
		state.send("session_left")
		helpers.assert_eq({ state.watch.pump(), state.left }, { true, 1 })
		state = opened({ on_session_left = false })
		state.send("session_left")
		helpers.assert_eq(state.watch.pump(), true)
		helpers.assert_eq(state.watch.snapshot(), Owner.FIELD)
	end)
end)

helpers.describe("focus watch owner: the caret of its field", function()
	helpers.it("shares the caret and says once that it moved", function()
		local state = opened()
		helpers.assert_eq(state.watch.take_caret_move(), false)
		state.send("caret", CARET); state.send("caret", { x = 11, y = 21, w = 1, h = 15 })
		state.watch.pump()
		helpers.assert_eq(placed(), { x = 11, y = 21, w = 1, h = 15 })
		helpers.assert_eq({ state.watch.take_caret_move(), state.watch.take_caret_move() }, { true, false })
		helpers.assert_eq(state.changes, {}, "a caret move changes no field")
	end)

	helpers.it("keeps the caret of a field that is confirmed after a refresh", function()
		local state = opened()
		state.send("caret", CARET)
		state.send("unknown"); state.send("snapshot")
		state.watch.pump()
		helpers.assert_eq(placed(), CARET)
		helpers.assert_eq(state.watch.take_caret_move(), true, "the move is still to be told")
	end)

	helpers.it("drops the caret and its move with another field", function()
		for name, change in pairs({ bus = { bus = ":1.8" }, path = { path = "/field/two" } }) do
			local state = opened()
			state.send("caret", CARET)
			state.send("snapshot", change)
			state.send("snapshot")
			state.watch.pump()
			helpers.assert_nil(placed(), name .. ": back in the first field, its caret is read again")
			helpers.assert_eq(state.watch.take_caret_move(), false, name)
		end
	end)

	helpers.it("places no caret that has no field", function()
		local state = opened()
		state.send("caret", CARET)
		state.send("unknown")
		state.send("caret", { x = 1, y = 2, w = 0, h = 3 })
		state.watch.pump()
		helpers.assert_eq(state.watch.take_caret_move(), false)
		state.send("snapshot")
		state.watch.pump()
		helpers.assert_nil(placed(), "a caret without a field replaces the one before it by none")
	end)

	helpers.it("forgets the caret with the worker that read it", function()
		local state = opened()
		state.send("caret", CARET)
		state.watch.pump()
		state.settled = true
		helpers.assert_eq(state.watch.stop(), true)
		state.sequence, state.asked, state.running = 0, 0, true
		helpers.assert_eq(state.watch.start(), true)
		helpers.assert_eq(state.watch.take_caret_move(), false)
		state.send("ready"); state.send("snapshot")
		state.watch.pump()
		helpers.assert_nil(placed(), "the new worker reads the caret itself")
	end)
end)

helpers.describe("focus watch owner: the age of what it was told", function()
	helpers.it("holds its field exactly one lease after the worker's last frame", function()
		local state = opened()
		state.now = state.now + LEASE_MS
		helpers.assert_eq(state.watch.pump(), true)
		helpers.assert_eq(state.watch.authority(), "field")
		helpers.assert_eq(state.watch.snapshot(), Owner.FIELD)
		state.now = state.now + 0.5
		helpers.assert_nil(state.watch.snapshot(), "too old, even before the pipe is read again")
		helpers.assert_eq(state.watch.authority(), "unanswered")
		helpers.assert_eq(state.watch.pump(), false)
		helpers.assert_eq(state.changes, { {} })
		helpers.assert_eq(state.cancels, 0, "a silent worker is not a dead one")
	end)

	helpers.it("admits a frame that waited one lease in the pipe, not longer", function()
		for waited, moved in pairs({ [LEASE_MS] = true, [LEASE_MS + 0.5] = false }) do
			local state = opened()
			state.send("caret", CARET)
			state.now = state.now + waited
			state.send("heartbeat")
			state.watch.pump()
			helpers.assert_eq(state.watch.take_caret_move(), moved, waited .. " ms")
			helpers.assert_eq(state.watch.snapshot() ~= nil, moved)
		end
	end)
end)
