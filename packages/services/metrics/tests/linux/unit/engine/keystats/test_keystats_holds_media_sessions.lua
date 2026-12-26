--- tests/unit/metrics/engine/keystats/test_keystats_holds_media_sessions.lua

--- ==============================================================================
--- MODULE: Keystats Holds, Media Keys and Sessions (Linux)
--- DESCRIPTION:
--- How long keys were held, which media keys were pressed, when a typing
--- session started, went idle and ended, and the sessions a crashed daemon
--- left open: what each one stores and that it is stored once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Timings = require("core.timing.engine.timings")

local DAY, APP = "2026-03-10", "editor"

--- Runs a body while the tap-hold engine answers this threshold.
local function with_threshold(value, body)
	local TapHold = require("tap_hold.engine.manager")
	local previous = TapHold.threshold_ms
	TapHold.threshold_ms = function() return value end
	local ok, failure = pcall(body)
	TapHold.threshold_ms = previous
	if not ok then error(failure, 0) end
end

--- The committed hold rows of one key, added up as SQLite adds them.
local function holds(w, code)
	local total = { sum_ms = 0, count = 0, max_ms = 0, tap_count = 0, hold_count = 0 }
	for _, args in ipairs(w.upserts("kc_hold")) do
		local row = args[1]
		if row.keycode == code then
			for _, field in ipairs({ "sum_ms", "count", "tap_count", "hold_count" }) do total[field] = total[field] + row[field] end
			total.max_ms = math.max(total.max_ms, row.max_ms)
		end
	end
	return total
end

helpers.describe("keystats measures how long keys are held", function()
	World.it("adds each press once and splits taps from holds at the engine's threshold", function(w)
		with_threshold(200, function()
			w.kl.record_hold(APP, 30, 199)
			w.kl.record_hold(APP, 30, 200)
			w.kl.record_hold(APP, 30, 0)
			w.kl.flush()
			helpers.assert_eq(holds(w, 30), { sum_ms = 399, count = 3, max_ms = 200, tap_count = 2, hold_count = 1 })
			local row = w.upserts("kc_hold")[1][1]
			helpers.assert_eq({ row.date, row.app }, { DAY, APP })
			w.kl.flush()
			helpers.assert_eq(holds(w, 30).count, 3)
			w.kl.record_hold(APP, 30, 900)
			w.kl.record_hold(APP, 31, 50)
			w.kl.flush()
			helpers.assert_eq(holds(w, 30), { sum_ms = 1299, count = 4, max_ms = 900, tap_count = 2, hold_count = 2 })
			helpers.assert_eq(holds(w, 31), { sum_ms = 50, count = 1, max_ms = 50, tap_count = 1, hold_count = 0 })
		end)
	end)

	World.it("keeps the duration but judges neither tap nor hold without a threshold", function(w)
		with_threshold(nil, function()
			w.kl.record_hold(APP, 30, 500)
			w.kl.flush()
			helpers.assert_eq(holds(w, 30), { sum_ms = 500, count = 1, max_ms = 500, tap_count = 0, hold_count = 0 })
		end)
	end)

	World.it("ignores a hold with no application, key or duration", function(w)
		for _, call in ipairs({ { "", 30, 10 }, { nil, 30, 10 }, { APP, nil, 10 }, { APP, "x", 10 }, { APP, 0, 10 },
			{ APP, -1, 10 }, { APP, 30, nil }, { APP, 30, -1 } }) do
			w.kl.record_hold(call[1], call[2], call[3])
		end
		w.kl.flush()
		helpers.assert_eq(#w.upserts("kc_hold"), 0)
		helpers.assert_eq(#w.committed, 0)
	end)
end)

helpers.describe("keystats counts media keys by their meaning", function()
	World.it("records a press and its release under one identity", function(w)
		helpers.assert_eq(w.kl.load_media_policy(), true)
		helpers.assert_eq(w.kl.media_id(164), "media.play_pause")
		helpers.assert_nil(w.kl.media_id(30), "a letter is no media key")
		helpers.assert_eq(w.kl.record_media_press(APP, 164, "66304"), true)
		helpers.assert_eq(w.kl.record_media_release(164, "66304", 320.9), true)
		helpers.assert_eq(w.kl.record_media_release(164, "66304", 10), false, "a press is released once")
		w.kl.flush()
		local rows = w.raw("media")
		helpers.assert_eq(#rows, 2)
		local press, release = rows[1], rows[2]
		helpers.assert_eq({ press.action, press.media_id, press.capture, press.device, press.app },
			{ "physical_media_press", "media.play_pause", "linux_evdev", "66304", APP })
		helpers.assert_eq(press.timestamp, DAY .. os.date(" %H:%M:%S", World.NOON) .. ".000")
		helpers.assert_eq({ release.action, release.hold_ms, release.media_id, release.capture, release.device,
			release.app, release.timestamp },
			{ "physical_media_release", 320, press.media_id, press.capture, press.device, press.app, press.timestamp })
		helpers.assert_eq(w.committed[1].media_threshold_ms, Timings.ms("keystats", "hold_threshold_ms"))
		helpers.assert_eq(#w.upserts("app_day"), 0, "a media key is no typed character")
	end)

	World.it("pairs each release with the press of its own device and key", function(w)
		w.kl.record_media_press(APP, 164, "1")
		w.kl.record_media_press("", 164, "22")
		helpers.assert_eq(w.kl.record_media_release(164, "3", 5), false)
		helpers.assert_eq(w.kl.record_media_release(30, "1", 5), false)
		helpers.assert_eq(w.kl.record_media_release(164, "22", 0), true)
		helpers.assert_eq(w.kl.record_media_release(164, "1", -1), false)
		w.kl.flush()
		local rows = w.raw("media")
		helpers.assert_eq(rows[2].app, "Unknown")
		helpers.assert_eq({ rows[3].device, rows[3].hold_ms }, { "22", 0 })
		helpers.assert_eq(#rows, 3)
	end)

	World.it("counts nothing without a media identity and a device", function(w)
		helpers.assert_eq(w.kl.record_media_press(APP, 30, "1"), false)
		for _, device in ipairs({ "0", "-1", "1a", "", "01" }) do
			helpers.assert_eq(w.kl.record_media_press(APP, 164, device), false, device)
		end
		helpers.assert_eq(w.kl.record_media_press(APP, 164, nil), false)
		helpers.assert_eq(w.kl.record_media_press(APP, 164, 12), false)
		helpers.assert_eq(w.kl.record_media_release(164, "1", nil), false)
		w.kl.flush()
		helpers.assert_eq(#w.committed, 0)
	end)

	World.it("keeps at most the newest presses while no media store is open", function(w)
		w.media_store = false
		for index = 1, 4097 do w.kl.record_media_press(APP, 164, tostring(index)) end
		w.media_store = true
		w.kl.flush()
		local rows = w.raw("media")
		helpers.assert_eq(#rows, 4096)
		helpers.assert_eq({ rows[1].device, rows[4096].device }, { "2", "4097" })
	end)
end)

--- The committed session rows as "kind" or "kind:duration".
local function sessions(w)
	local list = {}
	for _, row in ipairs(w.raw("sessions")) do
		list[#list + 1] = row.duration_ms and (row.kind .. ":" .. row.duration_ms) or row.kind
	end
	return list
end

helpers.describe("keystats follows the typing session", function()
	World.it("records the start, the idle span the periodic flush sees and the end", function(w)
		local idle = Timings.ms("keystats", "micro_idle_timeout_ms")
		w.type(APP, "ab")
		w.advance(idle + 1000)
		w.kl.flush()
		w.type(APP, "c")
		w.advance(Timings.ms("keystats", "session_timeout_ms") + 1000)
		w.kl.flush()
		helpers.assert_eq(sessions(w), { "session_start", "idle_start", "idle_end:1100",
			"session_end:" .. (idle + 1200) })
		for _, row in ipairs(w.raw("sessions")) do helpers.assert_eq(row.date, DAY) end
	end)

	World.it("ticks no session while recording is off", function(w)
		w.type(APP, "a")
		w.kl.set_script_paused(true)
		w.advance(3600000)
		w.kl.flush()
		helpers.assert_eq(sessions(w), { "session_start" })
	end)
end)

helpers.describe("keystats credits a crashed daemon's open session once", function()
	local function session_rows(w)
		local rows = {}
		for _, args in ipairs(w.upserts("session")) do rows[#rows + 1] = args[1] end
		return rows
	end

	World.it("credits the recorded session to its own day and application, then forgets it", function(w)
		w.kl.flush()
		local rows = session_rows(w)
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq({ rows[1].date, rows[1].app }, { "2026-03-09", "mail" })
		helpers.assert_eq(w.upserts("open_walk")[1][1], "[]")
		w.kl.flush()
		helpers.assert_eq(#session_rows(w), 1)
		helpers.assert_eq(#w.upserts("open_walk"), 1)
	end, { open_walk = '[{"date":"2026-03-09","app":"mail","session":[40,60000],"burst":null}]' })

	for index, record in ipairs({
		"not json",
		'{"date":"2026-03-09"}',
		'[1]',
		'[{"app":"mail","session":[40,60000]}]',
		'[{"date":"yesterday","app":"mail","session":[40,60000]}]',
		'[{"date":"2026-03-09","session":[40,60000]}]',
		'[{"date":"2026-03-09","app":"mail","session":[40]}]',
		'[{"date":"2026-03-09","app":"mail","session":40}]',
		'[{"date":"2026-03-09","app":"mail","session":[40,-1]}]',
		'[{"date":"2026-03-09","app":"mail","session":["40",60000]}]',
		'[{"date":"2026-03-09","app":"mail","session":[40,60000],"burst":[1]}]',
		'[{"date":"2026-03-09","app":"mail","session":[40,60000]},{"date":"bad","app":"x"}]',
	}) do
		World.it("credits nothing from the malformed record " .. index, function(w)
			w.kl.flush()
			helpers.assert_eq(#session_rows(w), 0)
			helpers.assert_eq(w.upserts("open_walk")[1][1], "[]", "the record is replaced")
		end, { open_walk = record })
	end

	World.it("records what stays open in a stable order, without any typed text", function(w)
		w.type("zed", "qqqqq")
		w.type("abc", "wwwww")
		w.kl.flush()
		local record = w.upserts("open_walk")[1][1]
		local first, second = record:find('"app":"abc"', 1, true), record:find('"app":"zed"', 1, true)
		helpers.assert_true(first ~= nil and second ~= nil and first < second, record)
		helpers.assert_true(record:find("qqq", 1, true) == nil and record:find("www", 1, true) == nil, record)
		helpers.assert_true(record:find('"date":"2026-03-10"', 1, true) ~= nil, record)
	end)
end)
