--- tests/unit/metrics/engine/lifecycle/test_watchers_idle_and_start.lua

--- ==============================================================================
--- MODULE: Idle Checks, Load Samples And The Start Of The Watchers (macOS)
--- DESCRIPTION:
--- The idle check closes typing rows and sessions and samples the load of the
--- Mac. These cases state what it writes and when, what a call before the
--- initialization is told, and that a running sample cannot be lost.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.watchers_world")

local WATCHERS = "metrics.engine.system.watchers"

--- Loads the module once more, before any initialization.
local function reload()
	package.loaded[WATCHERS] = nil
	return require(WATCHERS)
end

local function never() return false end

helpers.describe("watchers that are not initialized", function()
	helpers.it("do nothing and name the call and what is missing", function()
		for _, name in ipairs({ "check_idle", "perform_maintenance", "caffeinate_cb", "init_hardware_watchers",
			"stop_hardware_watchers" }) do
			world.run(function(_, w)
				local watchers = reload()
				w.lines = {}
				local ok, answer = pcall(watchers[name], 99)
				helpers.assert_eq({ ok, answer or false }, { true, false }, name)
				local text = table.concat(w.lines, "\n")
				for _, part in ipairs({ "error: ", name, "M.init()", "dependencies not initialized" }) do
					helpers.assert_true(text:find(part, 1, true) ~= nil, part .. " in " .. text)
				end
			end)
		end
	end)

	helpers.it("name what they were wrongly given, then accept the right state once", function()
		world.run(function(_, w)
			local watchers, state = reload(), {}
			local logger = package.loaded["core.logger.engine.logger"]
			for _, level in ipairs({ "start", "success", "warn", "error" }) do
				local write = logger[level]
				logger[level] = function(source, ...)
					helpers.assert_eq(source, "keystats.watchers")
					return write(source, ...)
				end
			end
			w.lines = {}
			helpers.assert_eq(watchers.init("state", never), false)
			helpers.assert_eq(watchers.init(state, "never"), false)
			helpers.assert_eq(watchers.init(state, never), true)
			helpers.assert_eq(watchers.init(state, never), true, "the same state again")
			helpers.assert_eq(w.lines, {
				"start: Initializing keystats watchers…",
				"error: M.init(): core_state must be a table — watchers non-functional.",
				"start: Initializing keystats watchers…",
				"error: M.init(): is_paused_fn must be a function — watchers non-functional.",
				"start: Initializing keystats watchers…",
				"success: Keystats watchers initialized.",
				"start: Initializing keystats watchers…",
				"warn: M.init() called more than once — ignoring duplicate call.",
			})
		end)
	end)
end)

helpers.describe("the idle check", function()
	--- Runs the check on a session whose last input was `silent` milliseconds ago.
	local function idle(silent, body)
		world.run(function(_, w)
			package.loaded["core.timing.engine.timings"].ms = function(_, name)
				return name == "micro_idle_timeout_ms" and 30000 or 60000
			end
			local watchers = reload()
			w.rows, w.flushes = {}, 0
			local journal = package.loaded["metrics.engine.journal.log_manager"]
			journal.append_log = function(entry) w.rows[#w.rows + 1] = entry.type return true end
			journal.flush_buffer = function() w.flushes = w.flushes + 1 end
			local state = { is_enabled = true, buffer_events = {}, session_start_time = 1, session_last_active = 1,
				is_micro_idle = false }
			watchers.init(state, never)
			w.now, w.lines = 1 + silent, {}
			body(watchers, w, state)
		end)
	end

	helpers.it("writes the pause of a session that began with the Mac's first millisecond, then its end", function()
		idle(30001, function(watchers, w)
			watchers.check_idle()
			helpers.assert_eq({ w.rows, w.flushes }, { { "idle_start" }, 0 })
			helpers.assert_true(w.logged("debug: Micro-idle started (30001 ms since the last input)."))
			w.now = 60002
			watchers.check_idle()
			helpers.assert_eq(w.rows, { "idle_start", "session_end" })
		end)
	end)

	helpers.it("samples the load as soon as its interval has passed, with top, and keeps the sample alive", function()
		idle(0, function(watchers, w)
			local tasks, asked = setmetatable({}, { __mode = "k" }), {}
			local lifecycle = package.loaded["core.process.adapters.task_lifecycle"]
			lifecycle.native = function(label, path)
				asked[#asked + 1] = label .. " " .. path
				local task = {}
				tasks[task] = true
				return task
			end
			lifecycle.start = function(_, label) asked[#asked + 1] = label return w.starts end
			w.now, w.starts = 60000, true
			watchers.check_idle()
			helpers.assert_eq(asked, { "Keystats system-load sample /usr/bin/top", "Keystats system-load sample" })
			collectgarbage()
			collectgarbage()
			helpers.assert_true(next(tasks) ~= nil, "a sample that runs is held")
		end)
	end)

	helpers.it("lets go of a sample that did not start", function()
		idle(0, function(watchers, w)
			local tasks = setmetatable({}, { __mode = "k" })
			local lifecycle = package.loaded["core.process.adapters.task_lifecycle"]
			lifecycle.native = function() local task = {} tasks[task] = true return task end
			lifecycle.start = function() return false end
			w.now = 60000
			watchers.check_idle()
			collectgarbage()
			collectgarbage()
			helpers.assert_eq(next(tasks), nil)
		end)
	end)

	helpers.it("survives a sample that answers at once, and names one without any text", function()
		world.run(function(watchers, w)
			watchers.init_hardware_watchers()
			package.loaded["core.process.adapters.task_lifecycle"].native = function(_, _, done) done(0, nil) end
			w.now = 10000000
			watchers.check_idle()
			helpers.assert_true(w.logged("error: System-load sample rejected: top returned incomplete or invalid metrics."),
				table.concat(w.lines, "\n"))
		end)
	end)
end)
