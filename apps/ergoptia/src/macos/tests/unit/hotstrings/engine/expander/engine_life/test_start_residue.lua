--- tests/unit/hotstrings/engine/expander/engine_life/test_start_residue.lua

--- ==============================================================================
--- MODULE: Starting Over What A Failed Start Left
--- DESCRIPTION:
--- Any native owner left over is rolled back before a start, a start that cannot
--- be completed says why and tears the rest down, and a good start reports it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local Life = require("tests.support.hotstrings.worlds.tap_life_world")
local it = helpers.it

local RESIDUE = "found partial native ownership"

local function mailbox() return require("diagnostics.engine.hid_diagnostic_mailbox") end

helpers.describe("start over leftovers", function()
	it("rolls back any one tap left enabled", function()
		for _, tap in ipairs(Life.TAPS) do
			World.with(function(w)
				w.taps[tap].enabled = true
				helpers.assert_eq(w.keymap.start(), true)
				helpers.assert_eq(w.logged("warn", RESIDUE), 1, tap)
				helpers.assert_eq(w.utils_stops, 1, "the window watchers are torn down too")
			end)
		end
	end)

	it("rolls back a diagnostic pump left running, and finds nothing on a clean start", function()
		World.with(function(w)
			local running = true
			mailbox().is_running = function() return running end
			mailbox().stop = function() running = false return true end
			mailbox().start = function() running = true return true end
			helpers.assert_eq(w.keymap.start(), true)
			helpers.assert_eq(w.logged("warn", RESIDUE), 1)
		end)
		World.with(function(w)
			helpers.assert_eq(w.keymap.start(), true)
			helpers.assert_eq(w.logged("warn", RESIDUE), 0)
		end)
	end)

	it("finds nothing left after a clean stop", function()
		Life.started(function(w)
			assert(w.keymap.stop() == true)
			w.clear()
			helpers.assert_eq(w.keymap.start(), true)
			helpers.assert_eq(w.logged("warn", RESIDUE), 0)
		end)
	end)

	it("refuses to start while the old action listener stays registered", function()
		Life.started(function(w)
			w.synthetic.unregister_action_listener = function() return false end
			assert(w.keymap.stop() == false)
			w.clear()
			helpers.assert_eq(w.keymap.start(), false)
			helpers.assert_eq(w.logged("warn", RESIDUE), 1)
		end)
	end)

end)

helpers.describe("start over leftovers it cannot read", function()
	it("names every probed tap, also from a running keymap", function()
		for _, tap in ipairs(Life.TAPS) do
			for _, running in ipairs({ true, false }) do
				World.with(function(w)
					if running then assert(w.keymap.start() == true) end
					w.clear()
					w.taps[tap].isEnabled = function() error("probe") end
					w.keymap.start()
					helpers.assert_eq(w.logged("error", "Keymap  eventtap"), 0, tap)
					helpers.assert_eq(w.logged("error", "eventtap state probe failed") > 0, true, tap)
				end)
			end
		end
	end)

	it("refuses to start when the leftovers will not stop", function()
		World.with(function(w)
			w.taps.mouse.enabled = true
			w.taps.mouse.stop = function(self) return self end
			helpers.assert_eq(w.keymap.start(), false)
			helpers.assert_eq(w.logged("error", "partial ownership could not be rolled back"), 1)
			helpers.assert_eq(w.taps.keyDown.enabled, false)
		end)
	end)

	it("revokes what was captured, even when already running", function()
		Life.started(function(w)
			local before = w.keymap.current_hotstring_lifecycle()
			helpers.assert_eq(w.keymap.start(), true)
			helpers.assert_eq(rawequal(w.keymap.current_hotstring_lifecycle(), before), false)
		end)
	end)
end)

--- The error lines and teardown of a start that `arrange(w)` makes fail.
local function refused_start(arrange, line)
	World.with(function(w)
		arrange(w)
		helpers.assert_eq(w.keymap.start(), false, line)
		helpers.assert_eq(w.logged("error", line), 1, line)
	end)
end

helpers.describe("start refusals", function()
	it("refuses when the ignored windows cannot be tracked", function()
		refused_start(function(w) w.tracking = nil end, "ignored-window tracking is not settled")
	end)

	it("tears everything down when the action listener or the pump refuses", function()
		for _, case in ipairs({
			{ function(w) w.synthetic.register_action_listener = function() return false end end,
				"Keymap action-listener start failed: false." },
			{ function() mailbox().start = function() return false end end, "diagnostic pump is unavailable" },
			{ function() mailbox().start = function() error("no pump") end end, "diagnostic pump is unavailable" },
		}) do
			World.with(function(w)
				case[1](w)
				helpers.assert_eq(w.keymap.start(), false)
				helpers.assert_eq(w.logged("error", case[2]), 1, case[2])
				helpers.assert_eq(w.utils_stops, 1, case[2])
			end)
		end
	end)

	it("says which way a tap failed, and tears everything down", function()
		for how, line in pairs({ raises = "Keymap keyDown eventtap start failed: revoked.",
			ignored = "Keymap keyDown eventtap start did not commit." }) do
			World.with(function(w)
				Life.refuse(w.taps.keyDown, how)
				helpers.assert_eq(w.keymap.start(), false)
				helpers.assert_eq(w.logged("error", line), 1, line)
				helpers.assert_eq(w.logged("error", "rolled back after keyDown eventtap failure"), 1)
				helpers.assert_eq(w.utils_stops, 1)
			end)
		end
	end)

	it("does not claim an uncommitted start for a tap it cannot read", function()
		World.with(function(w)
			Life.refuse(w.taps.keyDown, "unreadable")
			helpers.assert_eq(w.keymap.start(), false)
			helpers.assert_eq(w.logged("error", "start did not commit"), 0)
		end)
	end)

end)

helpers.describe("start with a troubled owner", function()
	it("accepts a tap that raised after it was enabled, with a warning", function()
		World.with(function(w)
			w.taps.keyDown.start = function(self) self.enabled = true error("late", 0) end
			helpers.assert_eq(w.keymap.start(), true)
			helpers.assert_eq(w.logged("warn", "keyDown eventtap start raised after native enablement: late."), 1)
		end)
		World.with(function(w)
			w.keymap.start()
			helpers.assert_eq(w.logged("warn", "raised after native enablement"), 0)
		end)
	end)

	it("tears everything down when the watchdog fails", function()
		World.with({ prepare = function(hs_stub, w)
			w.native_new = hs_stub.timer.new
			hs_stub.timer.new = function(delay, fn)
				if delay ~= 1 then return w.native_new(delay, fn) end
				return nil
			end
		end }, function(w)
			w.keymap.start()
			hs.timer.new = w.native_new
			helpers.assert_eq(w.utils_stops, 1)
		end)
	end)

	it("warns and goes on when the window watchers could not be prepared", function()
		for _, prepared in ipairs({ false, "raises" }) do
			World.with(function(w)
				w.utils.prewarm_ignored_win_watchers = function()
					if prepared == "raises" then error("no AX") end
					return prepared
				end
				helpers.assert_eq(w.keymap.start(), true)
				helpers.assert_eq(w.logged("warn", "watcher preparation incomplete"), 1)
			end)
		end
		World.with(function(w)
			w.keymap.start()
			helpers.assert_eq(w.logged("warn", "watcher preparation incomplete"), 0)
		end)
	end)
end)
