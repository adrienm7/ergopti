--- tests/unit/metrics/engine/keystats/test_keystats_open_record.lua

--- ==============================================================================
--- MODULE: Keystats Open Record (Linux)
--- DESCRIPTION:
--- The figures of the session and the burst each write records as still open,
--- which the next start reads after a crash, and the characters a session
--- summary must carry whole.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local Json = require("core.text.engine.json")
local Timings = require("core.timing.engine.timings")

local APP = "editor"
local BURST_GAP_MS = Timings.ms("keystats", "burst_gap_ms")
local SESSION_GAP_MS = Timings.ms("keystats", "session_gap_ms")

--- The last record of open sessions a case committed.
local function last_record(w)
	local records = w.upserts("open_walk")
	return records[#records][1]
end

--- The committed sessions, as { keys, milliseconds }.
local function sessions(w)
	local found = {}
	for _, args in ipairs(w.upserts("session")) do found[#found + 1] = Json.encode(args[1]) end
	table.sort(found)
	return found
end

helpers.describe("keystats records what is still open", function()
	World.it("with the count, the delays and the longest delay of a burst", function(w)
		w.kl.on_keydown("a", w.advance(100), APP)
		w.kl.on_keydown("b", w.advance(200), APP)
		w.kl.on_keydown("c", w.advance(50), APP)
		w.kl.flush()
		local records = Json.decode(last_record(w))
		helpers.assert_eq(records, { { date = "2026-03-10", app = APP, session = { 3, 250 },
			burst = { 3, 250, 200 * 200 + 50 * 50, 200 } } })
	end)

	Home.it("as a session alone once the burst has ended, credited after a crash", function()
		local record, recovered, stopped
		local function type_and_rest(w)
			w.type(APP, "abcd")
			w.advance(BURST_GAP_MS + 1)
			helpers.assert_true(BURST_GAP_MS + 1 < SESSION_GAP_MS, "a session outlives a burst")
			w.kl.flush()
		end
		World.run(function(w)
			type_and_rest(w)
			record = last_record(w)
			helpers.assert_eq(#w.upserts("burst"), 1, "the burst is credited")
			helpers.assert_eq(sessions(w), {}, "the session is not")
			w.kl.stop()
			stopped = sessions(w)
		end)
		World.run(function(w)
			w.kl.flush()
			recovered = sessions(w)
			helpers.assert_eq(#w.upserts("burst"), 0, "a credited burst is not credited again")
		end, { open_walk = record })
		helpers.assert_eq(#stopped, 1)
		helpers.assert_eq(recovered, stopped)
	end)

	World.it("as nothing once the session has ended", function(w)
		w.type(APP, "abcd")
		w.kl.flush()
		w.advance(SESSION_GAP_MS + 1)
		w.kl.flush()
		helpers.assert_eq(last_record(w), "[]")
		helpers.assert_eq(#sessions(w), 1)
	end)

	World.it("for a case where the start found an unread record, by clearing it", function(w)
		w.kl.flush()
		helpers.assert_eq(last_record(w), "[]")
	end, { writer = { read_open_walk = function() return nil, false end } })
end)

helpers.describe("keystats writes a summary other programs can read", function()
	World.it("with the usual escapes of an application's name", function(w)
		local name = "a\\b\"c\nd\re\tf\bg\fh\1i"
		w.type(name, "x")
		local json = w.kl.export_json()
		helpers.assert_true(json:find([["a\\b\"c\nd\re\tf\bg\fh\u0001i"]], 1, true) ~= nil, json)
		helpers.assert_eq(Json.decode(json).apps[name].keystrokes, 1)
	end)
end)
