--- tests/unit/shortcuts/test_config_read_failure_cached.lua

--- ==============================================================================
--- MODULE: A Failed config.toml Read Is Not Retried On Every Key
--- DESCRIPTION:
--- The tap keys, the script chords and the keyboard shortcuts load their
--- assignments from config.toml the first time a key asks. A failed read
--- left them unloaded, so every later press read the file again and raised
--- again: with the configuration folder on an unreachable network share, one
--- round trip per key for an answer that cannot change. The read is counted:
--- one failed read raises on every press without reading again, and an
--- applied configuration (the next configuration event) replaces the failure.
--- A share that comes back must not need a restart: the daemon's tick reads
--- config.toml again once config_read_retry_ms has passed and the keyboard is
--- quiet, never on a key, and logs the recovery once.
--- ==============================================================================

local helpers = require("tests.helpers")

local CONFIG = "/nonexistent/ergopti-unreachable/config.toml"
local PRESSES = 20

--- Loads `module_name` fresh over an unreadable config.toml and counts its reads.
--- @param module_name string
--- @param run function Receives (module, counter).
local function unreadable(module_name, run)
	-- The failure owner is loaded fresh too: it binds the logger shim when it
	-- loads, and an earlier test that swaps the shim leaves a kept copy logging
	-- to a table this test does not watch (the recovery then reads as unlogged).
	local names = { "settings.engine.paths", "gestures.engine.manager", "shortcuts.engine.config_load", module_name }
	local restore = helpers.keep_loaded(names)
	local Writer = require("core.text.engine.toml_codec.writer")
	local original = Writer.read_classified
	local Monotonic = require("core.logger.engine.monotonic")
	local Activity = require("core.events.input_activity")
	local Shim = require("core.logger.engine.shim")
	local real_now, real_info = Monotonic.now_ms, Shim.info
	local counter = { reads = 0, now = 1000000, readable = false, recoveries = 0 }
	Monotonic.now_ms = function() return counter.now end
	Shim.info = function(tag, format, ...)
		if type(format) == "string" and format:find("loaded again", 1, true) then counter.recoveries = counter.recoveries + 1 end
		return real_info(tag, format, ...)
	end
	Activity._reset()
	Writer.read_classified = function(path, ...)
		if path ~= CONFIG then return original(path, ...) end
		counter.reads = counter.reads + 1
		if counter.readable then return '[shortcuts.tap_keys]\nnumber_row_left = "screen_capture"\n', "ok" end
		return nil, "error", "EHOSTDOWN"
	end
	package.loaded["settings.engine.paths"] = { config = function() return CONFIG end }
	package.loaded["gestures.engine.manager"] = {
		is_assignable = function(id) return id == "screen_capture" end,
		execute_action = function() end,
	}
	package.loaded["shortcuts.engine.config_load"] = nil
	package.loaded[module_name] = nil
	local ok, failure = pcall(function() run(require(module_name), counter) end)
	Writer.read_classified = original
	Monotonic.now_ms, Shim.info = real_now, real_info
	Activity._reset()
	restore()
	if not ok then error(failure, 0) end
end

--- Asks `ask` PRESSES times; each must raise.
local function press(ask)
	for _ = 1, PRESSES do
		local answered = pcall(ask)
		helpers.assert_eq(answered, false, "an unreadable configuration raises")
	end
end

helpers.describe("shortcut owners: a failed configuration read is cached", function()
	helpers.it("config-read-cached: tap keys read config.toml once, then raise without reading", function()
		unreadable("shortcuts.engine.tap_keys", function(TapKeys, counter)
			press(function() return TapKeys.get_action("number_row_left") end)
			helpers.assert_eq(counter.reads, 1, "config.toml reads over " .. PRESSES .. " presses")
			local owner = {}
			helpers.assert_true(TapKeys.acquire_configuration(owner))
			local assignments = {}
			for _, key in ipairs(TapKeys.keys()) do assignments[key.id] = "none" end
			assignments.number_row_left = "screen_capture"
			helpers.assert_true(TapKeys.apply_configuration(owner, { assignments = assignments }))
			helpers.assert_true(TapKeys.release_configuration(owner))
			helpers.assert_eq(TapKeys.get_action("number_row_left"), "screen_capture", "an applied configuration replaces the failure")
			helpers.assert_eq(counter.reads, 1)
		end)
	end)

	helpers.it("config-read-cached: script chords read config.toml once, then raise without reading", function()
		unreadable("shortcuts.engine.script_chords", function(ScriptChords, counter)
			local slot = ScriptChords.slots()[1].id
			press(function() return ScriptChords.get_action(slot) end)
			helpers.assert_eq(counter.reads, 1, "config.toml reads over " .. PRESSES .. " presses")
			local owner = {}
			helpers.assert_true(ScriptChords.acquire_configuration(owner))
			local assignments = {}
			for _, entry in ipairs(ScriptChords.slots()) do assignments[entry.id] = "none" end
			assignments[slot] = "screen_capture"
			helpers.assert_true(ScriptChords.apply_configuration(owner, { assignments = assignments, chords_on = true }))
			helpers.assert_true(ScriptChords.release_configuration(owner))
			helpers.assert_eq(ScriptChords.get_action(slot), "screen_capture", "an applied configuration replaces the failure")
			helpers.assert_eq(counter.reads, 1)
		end)
	end)

	helpers.it("config-read-cached: keyboard shortcuts read config.toml once, then raise without reading", function()
		unreadable("shortcuts.engine.keyboard_shortcuts", function(Shortcuts, counter)
			press(function() return Shortcuts.get_assignments() end)
			helpers.assert_eq(counter.reads, 1, "config.toml reads over " .. PRESSES .. " presses")
		end)
	end)

	helpers.it("config-read-retry: a share that comes back brings the tap keys back off the key path", function()
		unreadable("shortcuts.engine.tap_keys", function(TapKeys, counter)
			local Timings = require("core.timing.engine.timings")
			local Activity = require("core.events.input_activity")
			local interval = Timings.ms("debounce", "config_read_retry_ms")
			press(function() return TapKeys.get_action("number_row_left") end)
			helpers.assert_eq(counter.reads, 1)
			counter.readable = true
			counter.now = counter.now + interval / 2
			helpers.assert_eq(TapKeys.retry_failed_load(), false, "not due yet")
			counter.now = counter.now + interval
			Activity.note_press(counter.now)
			helpers.assert_eq(TapKeys.retry_failed_load(), false, "never while keys arrive")
			press(function() return TapKeys.get_action("number_row_left") end)
			helpers.assert_eq(counter.reads, 1, "neither a due retry nor a press reads while the keyboard is busy")
			counter.now = counter.now + Timings.ms("debounce", "config_folder_idle_ms")
			helpers.assert_eq(TapKeys.retry_failed_load(), true, "read again once quiet")
			helpers.assert_eq(counter.reads, 2)
			helpers.assert_eq(counter.recoveries, 1, "the recovery is logged once")
			helpers.assert_eq(TapKeys.get_action("number_row_left"), "screen_capture")
			helpers.assert_eq(TapKeys.retry_failed_load(), false, "nothing left to retry")
			helpers.assert_eq(counter.reads, 2)
		end)
	end)

	helpers.it("config-read-retry: a retry that fails again backs off a whole interval", function()
		unreadable("shortcuts.engine.keyboard_shortcuts", function(Shortcuts, counter)
			local interval = require("core.timing.engine.timings").ms("debounce", "config_read_retry_ms")
			press(function() return Shortcuts.get_assignments() end)
			counter.now = counter.now + interval
			helpers.assert_eq(Shortcuts.retry_failed_load(), false)
			helpers.assert_eq(counter.reads, 2, "one retry once due")
			counter.now = counter.now + interval / 2
			helpers.assert_eq(Shortcuts.retry_failed_load(), false)
			helpers.assert_eq(counter.reads, 2, "the next retry waits a whole interval")
			counter.readable = true
			counter.now = counter.now + interval
			helpers.assert_eq(Shortcuts.retry_failed_load(), true)
			helpers.assert_eq(counter.recoveries, 1)
			helpers.assert_eq(type(Shortcuts.get_assignments()), "table")
		end)
	end)
end)
