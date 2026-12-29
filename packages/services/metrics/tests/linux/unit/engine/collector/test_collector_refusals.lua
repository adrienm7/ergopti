--- tests/unit/metrics/engine/collector/test_collector_refusals.lua

--- ==============================================================================
--- MODULE: Collector Refusals (Linux)
--- DESCRIPTION:
--- What a caller of the collector is told when it asks for something impossible,
--- and what an empty or missing value changes: nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Json = require("core.text.engine.json")
local with = require("tests.support.metrics.replaced")

local APP, DAY = "editor", "2026-03-10"
local SESSION_GAP_MS = require("core.timing.engine.timings").ms("keystats", "session_gap_ms")
local KEYSTATS, LEDGER = "metrics.engine.keystats", "metrics.engine.journal.device_ledger"

--- A machine sampler whose answers the case sets on `world.system`.
local function sampler(world)
	world.system = { events = {} }
	local system = world.system
	function system.bind_event_capture() end
	function system.bind() end
	function system.take_events() return system.events end
	function system.snapshot() return { values = {} } end
	function system.acknowledge() end
	function system.space_change_availability() return { measured = false, reason = system.reason } end
	return system
end

helpers.describe("the collector tells its caller what was wrong", function()
	for message, call in pairs({
		["record_marker needs a marker that closes a row"] = function(w) w.kl.record_marker(APP, "a", w.now) end,
		["a pointer withdrawal does not nest"] = function(w)
			w.kl.withdraw_for_pointer(function() w.kl.withdraw_for_pointer(function() end) end)
		end,
		["not a clipboard chord: cut"] = function(w) w.kl.record_clipboard_chord(APP, "cut", w.now) end,
		["an unmeasured metric names its reason"] = function(w) w.kl.unmeasured_kpis() end,
		["Missing system event capture timestamp"] = function(w)
			w.system.events = { { date = DAY, action = "lock" } }
			w.kl.flush()
		end,
		["Missing system event capture date"] = function(w)
			w.system.events = { { ts = DAY .. " 11:00:00", action = "lock" } }
			w.kl.flush()
		end,
	}) do
		World.it(message, function(w)
			local ok, failure = pcall(call, w)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
		end, { system = sampler })
	end
end)

helpers.describe("an empty key or name changes nothing", function()
	World.it("starts no typing burst, and keeps none going", function(w)
		w.kl.on_keydown("", w.advance(100), APP)
		helpers.assert_nil(w.kl.get_live_stats(w.now).last_input_time)
		w.kl.on_keydown("a", w.advance(100), APP)
		local typed_at = w.now / 1000
		w.kl.on_keydown("", w.advance(100), APP)
		helpers.assert_eq(w.kl.get_live_stats(w.now).last_input_time, typed_at)
	end)

	World.it("adds nothing to the live speed", function(w)
		w.type(APP, "abcdefghij")
		local before = w.kl.get_live_stats(w.now).wpm
		for _ = 1, 10 do w.kl.on_keydown("", w.now, APP) end
		helpers.assert_true(before > 0)
		helpers.assert_eq(w.kl.get_live_stats(w.now).wpm, before)
	end)

	World.it("names no character, while the key itself is counted", function(w)
		w.kl.record_app_key(APP, "", w.advance(100))
		w.kl.record_app_key(APP, nil, w.advance(100))
		helpers.assert_eq(w.kl.get_app_stats()[APP].keystrokes, 2)
		helpers.assert_eq(w.kl.get_range_payload(nil, nil, nil).today[APP].c, {})
	end)

	World.it("counts no suggestion for no application", function(w)
		w.kl.record_suggestion("", "llm", w.now)
		helpers.assert_eq(w.kl.get_app_stats(), {})
	end)

	World.it("releases no media key when the released key is unknown", function(w)
		-- The shared keys, with play/pause on the lowest code a key can have
		local read = require("core.fs.adapters.file_system").read_with_status
		with("core.fs.adapters.file_system", "read_with_status", function(...)
			local text, status = read(...)
			return (text:gsub('"linux_evdev": 164', '"linux_evdev": 1')), status
		end, function()
			helpers.assert_eq(w.kl.record_media_press(APP, 1, "7"), true)
			helpers.assert_eq(w.kl.record_media_release(nil, "7", 50), false)
			helpers.assert_eq(w.kl.record_media_release(1, "7", 50), true, "the pressed key is still held")
		end)
	end)

	World.it("reads an empty burst of a crashed run as none", function(w)
		w.kl.flush()
		helpers.assert_eq(w.upserts("session")[1][1].longest_chars, 40)
		helpers.assert_eq(#w.upserts("burst"), 0)
	end, { open_walk = '[{"date":"2026-03-09","app":"mail","session":[40,60000],"burst":{}}]' })
end)

helpers.describe("the collector's state for a diagnosis", function()
	World.it("names an unknown Linux device before it is started", function()
		local restore = helpers.keep_loaded({ KEYSTATS, LEDGER })
		package.loaded[KEYSTATS], package.loaded[LEDGER] = nil, nil
		local ok, status = pcall(function() return require(KEYSTATS).ledger_status() end)
		restore()
		helpers.assert_true(ok, tostring(status))
		helpers.assert_eq({ status.available, status.device_id }, { false, "linux-unknown" })
	end)

	World.it("counts a stop as one new generation", function(w)
		w.kl.flush()
		local before = w.kl.get_flush_status().generation
		w.kl.stop()
		helpers.assert_eq(w.kl.get_flush_status().generation, before + 1)
	end)

	World.it("stops at once when the last write settled without being saved", function(w)
		w.type(APP, "a")
		w.mode = "fail"
		helpers.assert_eq(w.kl.stop(), true, "no write is left to wait for")
		helpers.assert_eq({ #w.operations, w.operations[1].canceled }, { 1, true })
	end)

	World.it("lists the sessions left open by application, whatever order they began in", function(w)
		for round = 1, 20 do
			local apps, named = {}, {}
			for index = 1, 12 do
				apps[index] = string.format("app%02d-%d", (index * 5) % 12, round)
				w.type(apps[index], "a")
			end
			helpers.assert_eq(w.kl.flush(), true)
			table.sort(apps)
			local records = w.upserts("open_walk")
			for index, record in ipairs(Json.decode(records[#records][1])) do named[index] = record.app end
			helpers.assert_eq(named, apps)
			w.advance(SESSION_GAP_MS + 1)
		end
	end)
end)
