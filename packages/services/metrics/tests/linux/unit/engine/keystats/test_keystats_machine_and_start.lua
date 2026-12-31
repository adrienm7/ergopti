--- tests/unit/metrics/engine/keystats/test_keystats_machine_and_start.lua

--- ==============================================================================
--- MODULE: Keystats Machine State and Start (Linux)
--- DESCRIPTION:
--- What the collector writes of the machine's own state beside the typing, what
--- it does with the rows a previous version or start left behind, and the edges
--- of a day where an interval is closed for the user.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")

local DAY, NEXT_DAY, APP = "2026-03-10", "2026-03-11", "editor"
local LATE = os.time({ year = 2026, month = 3, day = 10, hour = 23, min = 59, sec = 50 })
local MIDNIGHT = os.time({ year = 2026, month = 3, day = 11, hour = 0, min = 0, sec = 0 })

--- A sampler holding the transitions and day totals a case sets.
local function sampler(world)
	local system = { events = {}, days = {}, acknowledged = {}, measured = true }
	world.system = system
	function system.bind_event_capture(admit, lock) system.admit, system.lock = admit, lock end
	function system.bind(database, device, loader) system.database, system.device, system.loader = database, device, loader end
	function system.take_events()
		local events = system.events
		system.events = {}
		return events
	end
	function system.snapshot() return { values = system.days } end
	function system.acknowledge(snapshot) system.acknowledged[#system.acknowledged + 1] = snapshot end
	function system.space_change_availability()
		return { measured = system.measured, reason = system.reason }
	end
	return system
end

local function transition(action) return { ts = "2026-03-10 11:00:00", date = DAY, action = action, metadata = { n = 1 } } end

helpers.describe("keystats writes the machine's state", function()
	World.it("writes each observed transition once, with its own instant", function(w)
		w.system.events = { transition("lock"), transition("unlock") }
		w.kl.flush()
		local rows = w.raw("system")
		helpers.assert_eq(#rows, 2)
		helpers.assert_eq({ rows[1].ts, rows[1].date, rows[1].action, rows[1].metadata },
			{ "2026-03-10 11:00:00", DAY, "lock", { n = 1 } })
		helpers.assert_eq(rows[2].action, "unlock")
		w.kl.flush()
		helpers.assert_eq(#w.raw("system"), 2)
	end, { system = sampler })

	World.it("drops the transitions observed while recording was off", function(w)
		w.system.events = { transition("lock") }
		w.kl.set_script_paused(true)
		w.kl.flush()
		w.kl.set_script_paused(false)
		w.kl.flush()
		helpers.assert_eq(#w.raw("system"), 0)
	end, { system = sampler })

	World.it("writes the day totals and lets the sampler retire what was committed", function(w)
		w.system.days = { [DAY] = { date = DAY, locked_ms = 5 } }
		w.mode = "fail"
		w.kl.flush()
		helpers.assert_eq(#w.system.acknowledged, 0, "a rolled back write acknowledges nothing")
		w.mode = "commit"
		w.kl.flush()
		helpers.assert_eq(#w.system.acknowledged, 1)
		helpers.assert_eq(w.upserts("system_day")[1][1], { date = DAY, locked_ms = 5 })
	end, { system = sampler })

	World.it("lets the sampler observe under the collector's own recording rule", function(w)
		helpers.assert_eq(w.system.admit(), true)
		w.kl.set_script_paused(true)
		helpers.assert_eq(w.system.admit(), false)
		w.kl.set_script_paused(false)
		w.kl.on_app_focus(APP, w.advance(0))
		w.system.lock(true, w.advance(1000))
		w.advance(5000)
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).app_time_ms, 1000, "the lock the sampler saw stops the clock")
	end, { system = sampler })

	World.it("reads the sampler's day totals only from the database it was bound to", function(w)
		helpers.assert_eq(w.system.database, w.db_path)
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(w.system.device, w.device, "the device its rows are written for")
		helpers.assert_eq({ w.system.loader(DAY) }, { "row", DAY })
		w.db_path = "/somewhere/else"
		local row, accepted = w.system.loader(DAY)
		helpers.assert_nil(row)
		helpers.assert_eq(accepted, false)
	end, { system = sampler, writer = { read_system_day = function(_, date) return "row", date end } })

	World.it("names the figures this session cannot measure", function(w)
		helpers.assert_eq(w.kl.unmeasured_kpis(), {})
		w.system.measured, w.system.reason = false, "platform_reason.x"
		helpers.assert_eq(w.kl.unmeasured_kpis(), { space_switches = "platform_reason.x" })
		helpers.assert_eq(w.kl.get_dashboard_payload({ include_prefetch = false }).driver_meta.unmeasured,
			{ space_switches = "platform_reason.x" })
		w.system.reason = nil
		helpers.assert_eq(pcall(w.kl.unmeasured_kpis), false, "an unmeasured figure must say why")
	end, { system = sampler })
end)

helpers.describe("keystats closes an interval at midnight for both days", function()
	World.it("dates the closing rows at midnight itself and keeps the live totals whole", function(w)
		w.set_wall(LATE)
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.kl.on_app_focus(APP, w.now)
		w.advance(30000)
		helpers.assert_eq(w.kl.get_app_stats()[APP].focus_time_ms, 30000)
		w.kl.flush()
		local utc = os.date("!%Y-%m-%d %H:%M:%S", MIDNIGHT)
		helpers.assert_eq(w.raw("switches")[1].ts, utc)
		helpers.assert_eq(w.raw("windows")[1].ts, utc)
		helpers.assert_eq(w.app_day(APP, DAY).app_time_ms, 10000)
		helpers.assert_eq(w.app_day(APP, NEXT_DAY).app_time_ms, 20000)
	end)

	World.it("records no empty interval for what was focused at midnight itself", function(w)
		w.set_wall(MIDNIGHT - 10)
		w.advance(10000)
		w.kl.set_window_title(APP, "a.lua", w.now)
		w.kl.on_app_focus(APP, w.now)
		w.advance(5000)
		w.kl.flush()
		helpers.assert_eq(#w.raw("switches"), 0)
		helpers.assert_eq(#w.raw("windows"), 0)
		helpers.assert_nil(w.app_day(APP, DAY).app_time_ms)
		helpers.assert_eq(w.app_day(APP, NEXT_DAY).app_time_ms, 5000)
	end)

	World.it("closes no window that was never named, and names no application twice", function(w)
		w.set_wall(LATE)
		w.kl.on_app_focus(APP, w.advance(0))
		w.advance(30000)
		w.kl.flush()
		helpers.assert_eq(#w.raw("windows"), 0)
		helpers.assert_eq(#w.raw("switches"), 1)
		helpers.assert_eq(#w.upserts("title"), 0)
	end)
end)

helpers.describe("keystats writes each foreground millisecond once around an exclusion", function()
	--- Focus, write, exclude, come back and write again.
	local function around(w, exclude)
		w.kl.on_app_focus(APP, w.advance(0))
		w.advance(5000)
		exclude(w)
		w.advance(60000)
		w.kl.set_script_paused(false)
		w.kl.on_app_focus(APP, w.now)
		w.advance(3000)
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).app_time_ms, 8000)
		w.advance(1000)
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).app_time_ms, 9000)
	end

	World.it("keeps counting after a pause that followed a written part", function(w)
		around(w, function()
			w.kl.flush()
			w.kl.set_script_paused(true)
		end)
	end)

	World.it("keeps counting after a pause that arrived while the part was being handed over", function(w)
		around(w, function()
			w.on_start = function()
				w.on_start = nil
				w.kl.set_script_paused(true)
			end
			w.kl.flush()
		end)
	end)

	World.it("keeps counting after a write the writer did not take", function(w)
		around(w, function()
			w.mode = "refuse"
			w.kl.flush()
			w.mode = "commit"
			w.kl.flush()
			w.kl.set_script_paused(true)
		end)
	end)
end)

local moved = {}

local reader = { read_legacy_category_scores = function() return moved.legacy end }
local writer = { drop_legacy_category_scores = function() moved.drops = moved.drops + 1; return moved.drop_ok end }
local function categories(w) return w.kl.get_dashboard_payload({ include_prefetch = false }).user_categories end

Home.it("moves the categories the database held into the category file, then drops them", function()
	moved.legacy, moved.drops, moved.drop_ok = { editor = { type = "Work", score = 2 } }, 0, true
	World.run(function(w)
		helpers.assert_eq(categories(w).editor, { type = "Work", score = 2 })
		helpers.assert_eq(moved.drops, 1)
	end, { reader = reader, writer = writer })
end)

helpers.describe("keystats takes over what a previous start left", function()
	Home.it("drops nothing when there is nothing to move or it cannot be read", function()
		for _, legacy in ipairs({ {}, false }) do
			moved.legacy, moved.drops, moved.drop_ok = legacy or nil, 0, true
			World.run(function(w)
				helpers.assert_eq(categories(w), {})
				helpers.assert_eq(moved.drops, 0)
			end, { reader = reader, writer = writer })
		end
	end)

	Home.it("keeps the categories in the database when the file cannot take them", function()
		moved.legacy, moved.drops, moved.drop_ok = { editor = { type = "Work", score = 2 } }, 0, true
		World.run(function(w)
			local path = require("metrics.engine.apps.category_file").path()
			local file = assert(io.open(path, "wb"))
			file:write("not a category file")
			file:close()
			moved.drops = 0
			w.kl.init(Home.options())
			helpers.assert_eq(moved.drops, 0)
			os.remove(path)
		end, { reader = reader, writer = writer })
	end)

	World.it("starts again from the default log folder when none is named", function(w)
		local ConfigPaths = require("settings.engine.paths")
		local keystats = w.kl
		keystats.init({ sqlite_path = w.db_path })
		helpers.assert_true(ConfigPaths.config("logs"):find(Home.path(), 1, true) == 1)
	end)

	World.it("runs the work left for later only for the start that asked for it", function(w)
		local ran = {}
		local DeviceLedger = require("metrics.engine.journal.device_ledger")
		local start, resolve = DeviceLedger.start, DeviceLedger.resolve
		DeviceLedger.start = function() ran[#ran + 1] = true end
		DeviceLedger.resolve = function() return { device_id = "linux-box", os_version = "1", host_signature = "h" } end
		local ok, failure = pcall(function()
			local later = {}
			local function defer(task) later[#later + 1] = task end
			w.kl.init(Home.options({ defer = defer }))
			w.kl.init(Home.options({ defer = defer }))
			helpers.assert_eq(#ran, 0, "nothing runs before the daemon asks")
			later[1]()
			helpers.assert_eq(#ran, 0, "a later start retires the earlier one's work")
			later[2]()
			helpers.assert_eq(#ran, 1)
		end)
		DeviceLedger.start, DeviceLedger.resolve = start, resolve
		if not ok then error(failure, 0) end
	end)

	World.it("registers the device the ledger names", function(w)
		local DeviceLedger = require("metrics.engine.journal.device_ledger")
		local resolve, start = DeviceLedger.resolve, DeviceLedger.start
		DeviceLedger.resolve = function() return { device_id = "linux-box-2", os_version = "6.1", host_signature = "sig" } end
		DeviceLedger.start = function() end
		local ok, failure = pcall(function()
			local seen
			w.on_register = function(...) seen = { ... } end
			w.kl.init(Home.options())
			require("tests.support.metrics.consent_fixture").enable(w.kl)
			w.type(APP, "a")
			w.kl.flush()
			helpers.assert_eq(w.device, "linux-box-2", "the rows are written for that device")
			helpers.assert_eq({ seen[1], seen[3], seen[4], seen[5] }, { "linux-box-2", "linux", "6.1", "sig" })
		end)
		DeviceLedger.resolve, DeviceLedger.start = resolve, start
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("keystats names and admits this device", function()
	--- The host's own name, without blanks.
	local function hostname()
		local file = assert(io.open("/proc/sys/kernel/hostname", "rb"))
		local name = file:read("*l")
		file:close()
		return (name:gsub("%s+", ""))
	end

	World.it("registers and writes under the host's name when the ledger names no device", function(w)
		local DeviceLedger = require("metrics.engine.journal.device_ledger")
		local resolve = DeviceLedger.resolve
		DeviceLedger.resolve = function() error("no identity") end
		local ok, failure = pcall(function()
			local seen
			w.on_register = function(...) seen = { ... } end
			w.kl.init(Home.options())
			require("tests.support.metrics.consent_fixture").enable(w.kl)
			w.type(APP, "a")
			w.kl.flush()
			local name = hostname()
			helpers.assert_eq(seen, { "linux-" .. name, name, "linux", "", name })
			helpers.assert_eq(w.device, "linux-" .. name)
			helpers.assert_eq(w.kl.get_privacy_state().storage_blocked, false, "a refused ledger blocks nothing")
		end)
		DeviceLedger.resolve = resolve
		if not ok then error(failure, 0) end
	end)

	local seen = {}
	local writer = {
		open_db = function(path, options)
			seen.path, seen.persistent = path, options.persistent_child
			return true
		end,
		close_db = function() seen.closed = (seen.closed or 0) + 1; return true end,
	}

	Home.it("opens the named database, with a long-lived child only for the daemon", function()
		World.run(function(w)
			helpers.assert_eq(seen.path, w.db_path)
			helpers.assert_eq(seen.persistent, false)
		end, { writer = writer })
		World.run(function() helpers.assert_eq(seen.persistent, true) end,
			{ writer = writer, init = { persistent_sqlite = true } })
	end)

	Home.it("closes the database it opened and could not admit, and no other", function()
		seen.closed = nil
		World.run(function() end, { writer = writer })
		helpers.assert_nil(seen.closed, "an admitted database stays open")
		World.run(function() end, { writer = { close_db = writer.close_db, register_device = function() return false end } })
		helpers.assert_eq(seen.closed, 1)
		World.run(function() end, { writer = { close_db = writer.close_db,
			open_db = function() return false, "sqlite_unavailable" end } })
		helpers.assert_eq(seen.closed, 1, "nothing was opened")
	end)

	World.it("does not credit the recorded session again when it starts over", function(w)
		w.type(APP, "ab")
		w.kl.flush()
		w.open_walk = '[{"date":"2026-03-09","app":"mail","session":[40,60000],"burst":null}]'
		w.kl.init(Home.options())
		require("tests.support.metrics.consent_fixture").enable(w.kl)
		w.kl.flush()
		for _, args in ipairs(w.upserts("session")) do
			helpers.assert_true(args[1].app ~= "mail", "a running collector owns its open record")
		end
	end)
end)
