--- tests/unit/shortcuts/keyboard/test_config_load_owner.lua

--- ==============================================================================
--- MODULE: Owner Of One Shortcut Configuration Load
--- DESCRIPTION:
--- What a shortcut module gets from its load owner: one read, a failure kept
--- and raised without reading, a retry only once due and while the keyboard is
--- quiet, and one log line each for the failure and for the recovery.
--- ==============================================================================

local helpers = require("tests.helpers")
local logged = require("tests.support.logger_capture")

local Loader = require("shortcuts.engine.config_load")
local Monotonic = require("core.logger.engine.monotonic")
local Activity = require("core.events.input_activity")
local Timings = require("core.timing.engine.timings")

local START = 5000000

--- Runs a body with a controlled monotonic clock and a quiet keyboard.
--- @param body function Receives the clock table { now }.
local function with_clock(body)
	local clock = { now = START }
	local real = Monotonic.now_ms
	Monotonic.now_ms = function() return clock.now end
	Activity._reset()
	local ok, err = pcall(body, clock)
	Monotonic.now_ms = real
	Activity._reset()
	if not ok then error(err, 0) end
end

--- One owner over a scripted read.
--- @param precheck boolean|nil Whether the module declares a precheck.
--- @return table owner, table state
local function owner(precheck)
	local state = { reads = 0, checks = 0, loaded = false, fail_read = false, fail_check = false }
	local opts = {
		log = "test.owner", label = "Test shortcuts",
		loaded = function() return state.loaded end,
		read = function()
			state.reads = state.reads + 1
			if state.fail_read then error("share unreachable", 0) end
			state.loaded = true
		end,
	}
	if precheck then
		opts.precheck = function()
			state.checks = state.checks + 1
			if state.fail_check then error("no catalogue yet", 0) end
		end
	end
	return Loader.new(opts), state
end

--- The lines of one level.
local function of_level(lines, level)
	local out = {}
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " then out[#out + 1] = line end
	end
	return out
end

local function interval() return Timings.ms("debounce", "config_read_retry_ms") end

helpers.describe("shortcut load owner: construction", function()
	helpers.it("config-load-owner: refuses an incomplete declaration", function()
		local complete = { log = "a", label = "b", read = function() end, loaded = function() return true end }
		helpers.assert_eq(type(Loader.new(complete).load), "function", "the complete declaration is accepted")
		local broken = { log = 1, label = false, read = "x", loaded = {}, precheck = "x" }
		for field, value in pairs(broken) do
			local opts = {}
			for key, kept in pairs(complete) do opts[key] = kept end
			opts[field] = value
			local ok, err = pcall(Loader.new, opts)
			helpers.assert_eq(ok, false, "a wrong " .. field .. " is refused at construction")
			helpers.assert_true(tostring(err):find("config_load.new needs", 1, true) ~= nil, field)
		end
		helpers.assert_eq(pcall(Loader.new, nil), false, "no declaration at all")
	end)
end)

helpers.describe("shortcut load owner: load and retry", function()
	helpers.it("config-load-owner: reads once, then answers from what is loaded", function()
		with_clock(function()
			local loader, state = owner(true)
			loader.load()
			loader.load()
			helpers.assert_eq(state.reads, 1)
			helpers.assert_eq(state.checks, 1)
			helpers.assert_eq(loader.failed(), false)
			helpers.assert_eq(loader.retry(), false, "nothing failed, nothing to retry")
		end)
	end)

	helpers.it("config-load-owner: a refused precheck reads nothing and is not kept", function()
		with_clock(function()
			local loader, state = owner(true)
			state.fail_check = true
			local ok, err = pcall(loader.load)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "no catalogue yet")
			helpers.assert_eq(state.reads, 0, "no read without the catalogue")
			helpers.assert_eq(loader.failed(), false, "not a failure of the file")
			state.fail_check = false
			loader.load()
			helpers.assert_eq(state.reads, 1, "the next ask reads as if nothing happened")
		end)
	end)

	helpers.it("config-load-owner: a failed read is logged once and raised again without reading", function()
		with_clock(function()
			local loader, state = owner()
			state.fail_read = true
			local errors = {}
			local lines = logged(function()
				for index = 1, 3 do
					local ok, err = pcall(loader.load)
					helpers.assert_eq(ok, false)
					errors[index] = err
				end
			end)
			helpers.assert_eq(errors, { "share unreachable", "share unreachable", "share unreachable" },
				"the cause is raised as it was, with no added position")
			helpers.assert_eq(state.reads, 1)
			helpers.assert_eq(loader.failed(), true)
			local reported = of_level(lines, "error")
			helpers.assert_eq(#reported, 1, "one ERROR for the whole outage")
			helpers.assert_true(reported[1]:find("test.owner Test shortcuts not loaded (share unreachable)", 1, true) ~= nil,
				reported[1])
		end)
	end)
end)

helpers.describe("shortcut load owner: retry", function()
	helpers.it("config-load-owner: retries at the due instant, never earlier and never while typing", function()
		with_clock(function(clock)
			local loader, state = owner(true)
			state.fail_read = true
			helpers.assert_eq(pcall(loader.load), false)
			state.fail_read = false
			helpers.assert_eq(loader.retry(START + interval() - 1), false, "not due")
			clock.now = START + interval()
			Activity.note_press(clock.now)
			helpers.assert_eq(loader.retry(clock.now), false, "a key just arrived")
			helpers.assert_eq(state.reads, 1)
			Activity._reset()
			local recovered
			local lines = logged(function() recovered = loader.retry(START + interval()) end)
			helpers.assert_eq(recovered, true, "due at the instant itself")
			helpers.assert_eq(state.reads, 2)
			helpers.assert_eq(state.checks, 2, "the retry runs the precheck too")
			helpers.assert_eq(loader.failed(), false)
			helpers.assert_eq(#of_level(lines, "info"), 1, "the recovery is logged once")
			helpers.assert_true(of_level(lines, "info")[1]:find("Test shortcuts loaded again", 1, true) ~= nil)
		end)
	end)

	helpers.it("config-load-owner: a retry refused by the precheck waits a whole interval more", function()
		with_clock(function(clock)
			local loader, state = owner(true)
			state.fail_read = true
			helpers.assert_eq(pcall(loader.load), false)
			state.fail_read, state.fail_check = false, true
			clock.now = START + interval()
			local answered
			local lines = logged(function() answered = loader.retry() end)
			helpers.assert_eq(answered, false, "the clock's own instant is used")
			helpers.assert_eq(state.reads, 1, "no read without the catalogue")
			helpers.assert_eq(#of_level(lines, "debug"), 1, "a repeated failure is only DEBUG")
			helpers.assert_true(of_level(lines, "debug")[1]:find("no catalogue yet", 1, true) ~= nil)
			helpers.assert_eq(#of_level(lines, "info") + #of_level(lines, "error"), 0)
			local ok, err = pcall(loader.load)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "no catalogue yet", "the latest cause is the one kept")
			state.fail_check = false
			helpers.assert_eq(loader.retry(clock.now + interval() - 1), false)
			helpers.assert_eq(state.reads, 1)
			helpers.assert_eq(loader.retry(clock.now + interval()), true)
		end)
	end)

	helpers.it("config-load-owner: clear forgets the failure, so the next ask reads", function()
		with_clock(function()
			local loader, state = owner()
			state.fail_read = true
			helpers.assert_eq(pcall(loader.load), false)
			loader.clear()
			helpers.assert_eq(loader.failed(), false)
			helpers.assert_eq(loader.retry(START + 10 * interval()), false)
			state.fail_read = false
			loader.load()
			helpers.assert_eq(state.reads, 2)
		end)
	end)
end)
