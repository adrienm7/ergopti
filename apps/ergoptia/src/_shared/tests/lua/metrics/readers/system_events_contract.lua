--- _shared/tests/lua/metrics/readers/system_events_contract.lua

--- ==============================================================================
--- MODULE: System Events Contract
--- DESCRIPTION:
--- The shared reducers behind the session, window, capture and connectivity
--- rows: each threshold at its exact value, each debounce, each refusal.
--- network_transitions_contract.lua compares the connectivity rows with Windows.
--- ==============================================================================

local M = {}

-- Set by register().
local helpers

--- A failing call, its message and, when `here`, its position in this file.
local function fails(message, body, here)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
	if here then helpers.assert_true(tostring(failure):find("system_events_contract%.lua:%d+: ") ~= nil, tostring(failure)) end
end




-- ===============================
-- ===============================
-- ======= 1/ Sessions ===========
-- ===============================
-- ===============================

local function session_cases()
	local Sessions = require("metrics.engine.system.session_events")
	local function tracker() return Sessions.new({ micro_idle_ms = 10, session_timeout_ms = 100 }) end

	helpers.it("(metrics-system) refuses timings at the caller's line", function()
		fails("session_events.new requires its timings", function() Sessions.new(nil) end, true)
		for _, key in ipairs({ "micro_idle_ms", "session_timeout_ms" }) do
			for _, value in ipairs({ "1", 0 }) do
				local opts = { micro_idle_ms = 10, session_timeout_ms = 100 }
				opts[key] = value
				fails("session_events.new: " .. key .. " must be a positive number", function() Sessions.new(opts) end, true)
			end
		end
		fails("session_events.new: the session timeout must exceed the idle timeout",
			function() Sessions.new({ micro_idle_ms = 10, session_timeout_ms = 10 }) end, true)
		helpers.assert_type(Sessions.new({ micro_idle_ms = 1, session_timeout_ms = 2 }), "table")
		fails("session_events input needs a time", function() tracker().input(nil, true) end)
		fails("session_events tick needs a time", function() tracker().tick("5") end)
	end)

	helpers.it("(metrics-system) ends and idles strictly after each timeout, from the last input", function()
		local one = tracker()
		helpers.assert_eq(one.tick(0), {})
		helpers.assert_eq(one.input(0, false), {})
		helpers.assert_eq(one.input(5, true), { { kind = Sessions.SESSION_START } })
		helpers.assert_eq(one.tick(15), {}, "ten is not past ten")
		helpers.assert_eq(one.tick(16), { { kind = Sessions.IDLE_START } })
		helpers.assert_eq(one.tick(17), {}, "one span, one start")
		helpers.assert_eq(one.tick(105), {}, "a hundred is not past a hundred")
		helpers.assert_eq(one.input(105, true), { { kind = Sessions.IDLE_END, duration_ms = 90 } })
		helpers.assert_eq(one.input(205, true), {}, "a hundred is not past a hundred")
		helpers.assert_eq(one.input(306, true),
			{ { kind = Sessions.SESSION_END, duration_ms = 200 }, { kind = Sessions.SESSION_START } })
		helpers.assert_eq(one.tick(407), { { kind = Sessions.SESSION_END, duration_ms = 0 } })
		helpers.assert_eq(one.stop(), {}, "no session is open")
	end)

	helpers.it("(metrics-system) never counts a negative span, and forks its whole state", function()
		local one = tracker()
		one.input(50, true)
		one.tick(61)
		helpers.assert_eq(one.input(40, true), { { kind = Sessions.IDLE_END, duration_ms = 0 } })
		helpers.assert_eq(one.stop(), { { kind = Sessions.SESSION_END, duration_ms = 0 } })
		one.input(100, true)
		one.tick(111)
		local twin = one.fork()
		helpers.assert_eq(twin.input(120, false), { { kind = Sessions.IDLE_END, duration_ms = 10 } })
		helpers.assert_eq(one.stop(), { { kind = Sessions.SESSION_END, duration_ms = 0 } })
	end)
end




-- ===============================
-- ===============================
-- ======= 2/ Windows ============
-- ===============================
-- ===============================

--- A reducer and what it recorded; see(changes) observes one window.
local function topology()
	local Topology = require("metrics.engine.system.window_topology")
	local rows = {}
	local reducer = Topology.new(function(kind, fields) rows[#rows + 1] = { kind, fields } end)
	local function see(changes, times)
		local o = { window = 1, x = 0, y = 0, w = 400, h = 300, state = "normal", monitor = { id = "A", width = 1000 } }
		for key, value in pairs(changes or {}) do o[key] = value end
		for _ = 1, times or 1 do reducer.observe(o, "App") end
	end
	return see, rows, reducer, Topology
end

local function window_cases()
	helpers.it("(metrics-system) snaps a normal window near half its monitor", function()
		local _, _, _, Topology = topology()
		helpers.assert_eq(Topology.classify_state("normal", 504, 1000), "snapped")
		helpers.assert_eq(Topology.classify_state("normal", 505, 1000), "normal")
		helpers.assert_eq(Topology.classify_state("normal", 0, 0), "normal")
		helpers.assert_eq(Topology.classify_state("normal", 0, nil), "normal")
		helpers.assert_eq(Topology.classify_state("normal", 0, 1), "snapped", "half of one point is none")
		helpers.assert_eq(Topology.classify_state("maximized", 500, 1000), "maximized")
		helpers.assert_eq(Topology.classify_state("minimized", 500, 1000), "minimized")
		fails("unknown window state: snapped", function() Topology.classify_state("snapped", 1, 1) end)
		fails("the topology reducer needs a recorder", function() Topology.new() end)
	end)

	helpers.it("(metrics-system) refuses an observation without its window or a side", function()
		local _, _, reducer = topology()
		fails("a topology observation names its window", function() reducer.observe(nil, "App") end)
		fails("a topology observation names its window", function() reducer.observe({ x = 0, y = 0, w = 1, h = 1 }, "App") end)
		for _, key in ipairs({ "x", "y", "w", "h" }) do
			local o = { window = 1, x = 0, y = 0, w = 1, h = 1, state = "normal" }
			o[key] = nil
			fails("a topology observation needs its " .. key, function() reducer.observe(o, "App") end)
		end
	end)

	helpers.it("(metrics-system) records a move or a resize past its threshold, held two polls", function()
		for _, case in ipairs({
			{ { x = 10, y = 10 }, nil }, { { w = 408, h = 308 }, nil },
			{ { x = 11 }, "window_move", { from_x = 0, from_y = 0, to_x = 11, to_y = 0 } },
			{ { y = -11 }, "window_move", { from_x = 0, from_y = 0, to_x = 0, to_y = -11 } },
			{ { w = 391 }, "window_resize", { old_w = 400, old_h = 300, new_w = 391, new_h = 300 } },
			{ { h = 309, x = 50 }, "window_resize", { old_w = 400, old_h = 300, new_w = 400, new_h = 309 } },
			{ { state = "maximized", w = 900 }, "window_state_change",
				{ from_state = "normal", to_state = "maximized", x = 0, y = 0, w = 900, h = 300 } },
		}) do
			local see, rows = topology()
			see()
			see(case[1])
			helpers.assert_eq(#rows, 0, "one poll is a drag in progress")
			see(case[1], 3)
			if case[2] then
				case[3].app = "App"
				helpers.assert_eq(rows, { { case[2], case[3] } })
			else
				helpers.assert_eq(rows, {})
			end
		end
	end)

	helpers.it("(metrics-system) starts over for another window, after a return, and on reset", function()
		local see, rows, reducer = topology()
		see()
		see({ window = 2, w = 900 }, 3)
		helpers.assert_eq(rows, {}, "another window is a new baseline")
		see({ window = 2, w = 900, x = 20 })
		see({ window = 2, w = 900 })
		see({ window = 2, w = 900, x = 20 })
		helpers.assert_eq(rows, {}, "a shift undone does not count towards the next")
		reducer.reset()
		see({ x = 50 }, 2)
		helpers.assert_eq(rows, {})
		see({ x = 50, w = 500 })
		see({ x = 80 })
		helpers.assert_eq(rows, {}, "another kind of change starts its own count")
		see({ x = 80 })
		helpers.assert_eq(rows[1][1], "window_move")
		see({ x = 80 }, 3)
		helpers.assert_eq(#rows, 1, "a settled change is recorded once")
		see({ x = 200 })
		helpers.assert_eq(#rows, 1, "the count starts over once a change is recorded")
		see({ x = 300 })
		helpers.assert_eq(rows[2][2].to_x, 300, "a change held two polls is written as last seen")
	end)
end

local function monitor_cases()
	helpers.it("(metrics-system) names the metadata keys each window row carries", function()
		local _, _, _, Topology = topology()
		helpers.assert_eq(Topology.KINDS, {
			window_state_change = { "from_state", "to_state", "x", "y", "w", "h" },
			window_resize = { "old_w", "old_h", "new_w", "new_h" },
			window_move = { "from_x", "from_y", "to_x", "to_y" },
			monitor_focus_change = { "from_monitor", "to_monitor" },
		})
	end)

	helpers.it("(metrics-system) carries no pending change into a new baseline", function()
		for _, restart in ipairs({ function(_, reducer) reducer.reset() end, function(see) see({ window = 2 }) end }) do
			local see, rows, reducer = topology()
			local window = 1
			see()
			see({ x = 50, monitor = { id = "B" } })
			restart(see, reducer)
			window = 3
			see({ window = window })
			see({ window = window, x = 50, monitor = { id = "B" } })
			helpers.assert_eq(rows, {})
		end
		local see, rows, reducer = topology()
		see()
		reducer.reset()
		see({ x = 50 }, 3)
		helpers.assert_eq(rows, {}, "the same window after a reset is a baseline")
		see({ x = 100 }, 2)
		see({ x = 150 })
		helpers.assert_eq(#rows, 1, "a change just recorded starts the next count from nothing")
	end)

	helpers.it("(metrics-system) measures from any width but none", function()
		local see, rows = topology()
		see({ w = 1 })
		see({ w = 1, x = 50 }, 2)
		helpers.assert_eq(#rows, 1)
		see({ window = 2, w = 0 })
		see({ window = 2 }, 3)
		helpers.assert_eq(#rows, 1, "a window seen without a width is read again as new")
	end)

	helpers.it("(metrics-system) counts each monitor target on its own", function()
		local see, rows = topology()
		see()
		see({ monitor = { id = "B" } })
		see({ monitor = { id = "C" } })
		helpers.assert_eq(rows, {})
		see({ monitor = { id = "C" } })
		helpers.assert_eq(rows, { { "monitor_focus_change", { app = "App", from_monitor = "A", to_monitor = "C" } } })
	end)

	helpers.it("(metrics-system) keeps each small drift as the new reference", function()
		local see, rows = topology()
		see()
		for x = 8, 48, 8 do see({ x = x }) end
		helpers.assert_eq(rows, {})
	end)
end

local function focus_cases()
	helpers.it("(metrics-system) counts a monitor afresh once a change is recorded, even one seen meanwhile", function()
		local Topology = require("metrics.engine.system.window_topology")
		local rows, reducer = {}, nil
		local function see(window, monitor)
			reducer.observe({ window = window, x = 0, y = 0, w = 400, h = 300, state = "normal",
				monitor = { id = monitor, width = 1000 } }, "App")
		end
		reducer = Topology.new(function(_, fields)
			rows[#rows + 1] = fields.from_monitor .. fields.to_monitor
			if #rows > 1 then return end
			reducer.reset()
			see(2, "B")
			see(2, "C")
		end)
		see(1, "A")
		see(1, "B")
		see(1, "B")
		see(2, "C")
		helpers.assert_eq(rows, { "AB" }, "one poll since the recorded change")
		see(2, "C")
		helpers.assert_eq(rows, { "AB", "BC" })
	end)

	helpers.it("(metrics-system) records a monitor change held two polls, from a known monitor", function()
		local see, rows = topology()
		local B = { id = "B", width = 1000 }
		see()
		see({ monitor = B })
		see()
		see({ monitor = B })
		helpers.assert_eq(rows, {}, "a flicker is not a change")
		see({ monitor = B })
		helpers.assert_eq(rows, { { "monitor_focus_change", { app = "App", from_monitor = "A", to_monitor = "B" } } })
		see({ monitor = B }, 3)
		helpers.assert_eq(#rows, 1)
		see({ monitor = { id = "C" } })
		see({ monitor = B })
		see({ monitor = { id = "D" } })
		helpers.assert_eq(#rows, 1, "another monitor starts its own count")
		see({ monitor = false }, 3)
		see({ monitor = { id = 7 } }, 3)
		helpers.assert_eq(#rows, 1, "an unnamed monitor is none")
	end)

	helpers.it("(metrics-system) takes the first monitor seen as the origin, without a row", function()
		local see, rows = topology()
		see({ monitor = false })
		see({}, 3)
		helpers.assert_eq(rows, {})
		see({ monitor = { id = "B" } }, 2)
		helpers.assert_eq(rows[1][2].from_monitor, "A")
	end)
end




-- ===============================
-- ===============================
-- ======= 3/ Capture ============
-- ===============================
-- ===============================

--- The process names counted as a capture, written out: a name emptied in the
--- list would otherwise still match itself.
local CAPTURE_PROGRAMS = {
	linux = { "obs", "zoom", "teams-for-linux", "webex", "discord", "simplescreenrec", "kazam", "peek",
		"vokoscreenng", "kooha", "gpu-screen-reco", "wf-recorder", "wl-screenrec", "flameshot", "spectacle" },
	macos = { "com.obsproject.obs-studio", "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2",
		"com.cisco.webexmeetingsapp", "cisco-systems.spark", "com.hnc.discord", "com.loom.desktop",
		"com.techsmith.camtasia2023", "com.techsmith.camtasia2024", "com.techsmith.camtasia2025",
		"com.wulkano.kap", "pl.maketheweb.cleanshotx", "net.telestream.screenflow10" },
}

local function capture_cases()
	local Capture = require("metrics.engine.system.capture_presence")

	helpers.it("(metrics-system) finds a listed capture program whatever its case", function()
		for _, os_name in ipairs({ "linux", "macos" }) do
			local set = Capture.program_set(os_name)
			for _, name in ipairs(Capture.PROGRAMS[os_name]) do
				helpers.assert_eq(Capture.sample({ "bash", name:upper() }, set), { status = "active", exe = name }, name)
			end
			helpers.assert_eq(Capture.PROGRAMS[os_name], CAPTURE_PROGRAMS[os_name])
		end
		fails("no capture-program list for plan9", function() Capture.program_set("plan9") end)
		local set = Capture.program_set("linux")
		helpers.assert_eq(Capture.sample(nil, set), { status = "unknown" })
		helpers.assert_eq(Capture.sample({ 5, "bash" }, set), { status = "inactive" })
		helpers.assert_eq(Capture.KINDS, { screen_recording_start = { "exe" }, screen_recording_end = { "exe" } })
	end)

	helpers.it("(metrics-system) keeps the accepted state on a sample it cannot read", function()
		local kept = { accepted = false, changed = false, next_active = true, next_exe = "obs" }
		for _, sample in ipairs({ false, { status = "unknown" }, { status = "active" }, { status = "active", exe = "" },
			{ status = "active", exe = 5 }, { status = "other", exe = "obs" } }) do
			helpers.assert_eq(Capture.reduce(true, "obs", sample or nil), kept)
		end
		helpers.assert_eq(Capture.reduce(false, "", { status = "inactive" }),
			{ accepted = true, changed = false, next_active = false, next_exe = "" })
		helpers.assert_eq(Capture.reduce(true, "obs", { status = "active", exe = "zoom" }),
			{ accepted = true, changed = false, next_active = true, next_exe = "obs" })
	end)

	helpers.it("(metrics-system) records one start and one end, naming the first program", function()
		local rows = {}
		local tracker = Capture.new(function(kind, fields) rows[#rows + 1] = { kind, fields } end)
		helpers.assert_eq(tracker.active(), false)
		tracker.close("App")
		helpers.assert_eq(tracker.observe({ status = "unknown" }, "App"), false)
		helpers.assert_eq(tracker.observe({ status = "active", exe = "obs" }, "App"), true)
		helpers.assert_eq(tracker.observe({ status = "active", exe = "zoom" }, "App"), true)
		helpers.assert_eq(tracker.active(), true)
		tracker.observe({ status = "inactive" }, "Other")
		helpers.assert_eq(rows, { { "screen_recording_start", { app = "App", exe = "obs" } },
			{ "screen_recording_end", { app = "Other", exe = "obs" } } })
		tracker.observe({ status = "active", exe = "zoom" }, "App")
		tracker.close("Last")
		tracker.close("Last")
		helpers.assert_eq(rows[4], { "screen_recording_end", { app = "Last", exe = "zoom" } })
		helpers.assert_eq({ #rows, tracker.active() }, { 4, false })
		fails("the capture tracker needs a recorder", function() Capture.new() end)
	end)
end




-- ====================================
-- ====================================
-- ======= 4/ Connectivity ============
-- ====================================
-- ====================================

local function network_cases()
	local Network = require("metrics.engine.system.network_transitions")
	local function options()
		return { record = function() end, reach = function() end, vpn = function() end, now_ms = function() return 0 end,
			on_error = function() end, reach_ms = 1, vpn_ms = 1 }
	end

	helpers.it("(metrics-system) refuses a sampler missing a port or a cadence", function()
		helpers.assert_type(Network.new(options()), "table")
		fails("the network sampler needs a recorder", function() Network.new(nil) end)
		for field, message in pairs({ record = "needs a recorder", reach = "needs two probes", vpn = "needs two probes",
			now_ms = "needs a clock and an error sink", on_error = "needs a clock and an error sink",
			reach_ms = "needs positive cadences", vpn_ms = "needs positive cadences" }) do
			for _, value in ipairs({ "1", 0 }) do
				local opts = options()
				opts[field] = value
				fails("the network sampler " .. message, function() Network.new(opts) end)
			end
		end
	end)

	helpers.it("(metrics-system) starts a probe again only once it answered and its cadence passed", function()
		local starts, answer, now = 0, nil, 0
		local opts = options()
		opts.reach_ms, opts.now_ms = 10, function() return now end
		opts.reach = function(done) starts, answer = starts + 1, done end
		local sampler = Network.new(opts)
		local function tick_at(at)
			now = at
			sampler.tick()
			return starts
		end
		helpers.assert_eq(tick_at(0), 1)
		helpers.assert_eq(tick_at(20), 1, "still in flight")
		answer("up")
		helpers.assert_eq(tick_at(20), 2)
		answer("up")
		helpers.assert_eq(tick_at(29), 2, "not before the cadence")
		helpers.assert_eq(tick_at(30), 3)
		local errors = {}
		opts.reach, opts.on_error = function() error("gone", 0) end, function(message) errors[#errors + 1] = message end
		Network.new(opts).tick()
		helpers.assert_eq(errors, { "reach probe could not start; the state is kept: gone" })
	end)

	helpers.it("(metrics-system) reports a row the recorder refused", function()
		local errors, opts = {}, options()
		opts.record = function() error("full", 0) end
		opts.reach = function(answer) answer("down") end
		opts.vpn = function(answer) answer("up") end
		opts.on_error = function(message) errors[#errors + 1] = message end
		Network.new(opts).tick()
		helpers.assert_eq(errors, { "vpn transition not recorded: full", "reach transition not recorded: full" })
	end)

	helpers.it("(metrics-system) counts a Wi-Fi change by the Windows rule", function()
		local function change(state, previous, hash, before)
			return Network.is_wifi_change({ connection_state = state, prev_connection_state = previous,
				ssid_hash = hash, prev_ssid_hash = before })
		end
		helpers.assert_eq(Network.is_wifi_change("meta"), false)
		helpers.assert_eq(Network.is_wifi_change(5), false)
		helpers.assert_eq(Network.is_wifi_change(nil), false)
		helpers.assert_eq(change("connected", "disconnected"), true)
		helpers.assert_eq(change("disconnected", "connected"), true)
		helpers.assert_eq(change("connected", "connected", "a", "b"), true)
		helpers.assert_eq(change("connected", nil, "a", "b"), true)
		helpers.assert_eq(change("disconnected", nil, nil, "b"), true)
		for index, case in ipairs({
			{ "connected", "connected", "a", "a" }, { "connected", "connected", "", "b" },
			{ "connected", "connected", "a", "" }, { "connected", "connected", "a", nil },
			{ "connected", "connected", 5, "b" }, { "connected", nil, "a", nil }, { "connected", "other", "a", "b" },
			{ "other", "connected", "a", "b" }, { "other", "disconnected", "a", "b" }, { "disconnected", nil, nil, "" },
			{ "disconnected", nil }, { "disconnected", "disconnected", "a", "b" }, { "connected", nil },
			{ "other", nil, "a", "b" },
		}) do
			helpers.assert_eq(change(case[1], case[2], case[3], case[4]), false, "case " .. index)
		end
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	helpers.describe("system event reducers (metrics-system)", function()
		session_cases()
		window_cases()
		monitor_cases()
		focus_cases()
		capture_cases()
		network_cases()
	end)
end

return M
