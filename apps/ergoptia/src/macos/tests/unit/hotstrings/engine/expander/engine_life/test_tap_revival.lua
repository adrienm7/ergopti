--- tests/unit/hotstrings/engine/expander/engine_life/test_tap_revival.lua

--- ==============================================================================
--- MODULE: A Tap macOS Disabled
--- DESCRIPTION:
--- The watchdog restarts a disabled tap, says once when it cannot, says when it
--- recovers, and only an outage of the key-down tap makes the text unknown.
--- ==============================================================================

local helpers = require("tests.helpers")
local Life = require("tests.support.hotstrings.worlds.tap_life_world")
local it = helpers.it

local watch, refuse = Life.watch, Life.refuse

helpers.describe("watchdog revival", function()
	it("says a disabled tap is re-enabled, quietly for the mouse", function()
		for _, tap in ipairs(Life.TAPS) do
			Life.started(function(w)
				w.taps[tap].enabled = false
				watch()
				helpers.assert_eq(w.taps[tap].enabled, true)
				local level = tap == "mouse" and "debug" or "warn"
				local line = "macOS disabled the " .. Life.NAMES[tap] .. " event tap"
				helpers.assert_eq(w.logged(level, line), 1, tap)
				helpers.assert_eq(w.logged("info", "event tap re-enabled after its outage"), 0)
			end)
		end
	end)

	it("forgets the text for a key-down outage alone", function()
		for _, tap in ipairs(Life.TAPS) do
			Life.started(function(w)
				w.type("ab")
				w.taps[tap].enabled = false
				watch()
				helpers.assert_eq(w.state.buffer, tap == "keyDown" and "" or "ab", tap)
			end)
		end
	end)

	it("keeps the text of a paused keymap", function()
		Life.started(function(w)
			w.state.buffer, w.state.processing_paused = "ab", true
			w.taps.keyDown.enabled = false
			watch()
			helpers.assert_eq(w.state.buffer, "ab")
		end)
	end)

	it("tells the outage owners which half of the keys was missed", function()
		for _, tap in ipairs(Life.TAPS) do
			local heard = { exposure = {}, pairing = {}, flushed = 0, shift = 0 }
			local owner = { new = function()
				return { reset = function() heard.shift = heard.shift + 1 end, disarm = function() end,
					key_down = function() return false end, flags_changed = function() end }
			end }
			Life.started(function(w)
				require("core.logger.engine.keystroke_integrity").note_exposure = function(what)
					heard.exposure[#heard.exposure + 1] = what
				end
				local Health = require("core.logger.engine.key_event_health")
				Health.note_transition = function(what) heard.pairing[#heard.pairing + 1] = what end
				Health.flush = function() heard.flushed = heard.flushed + 1 end
				heard.shift = 0
				watch()
				helpers.assert_eq({ #heard.exposure, #heard.pairing, heard.shift }, { 0, 0, 0 }, "healthy")
				w.taps[tap].enabled = false
				watch()
				local typed = tap == "keyDown" or tap == "keyUp"
				helpers.assert_eq(heard.exposure, tap == "keyDown" and { "a keyDown event-tap outage" } or {}, tap)
				helpers.assert_eq({ #heard.pairing, heard.shift }, { typed and 1 or 0, typed and 1 or 0 }, tap)
				helpers.assert_eq(heard.flushed, 2)
			end, { modules = { ["keyboard.adapters.one_shot_shift"] = owner } })
		end
	end)

	it("forgets which Shift is held only when the modifier tap was off", function()
		for tap, side in pairs({ keyDown = "left", flags = "none" }) do
			Life.started(function(w)
				w.edge(56, { flags = { shift = true } })
				w.taps[tap].enabled = false
				watch()
				helpers.assert_eq(w.keymap.get_shift_side() or "none", side, tap)
			end)
		end
	end)
end)

helpers.describe("watchdog outage", function()
	it("names each tap it cannot restart once, as an error for the typing taps", function()
		Life.started(function(w)
			for _, tap in ipairs(Life.TAPS) do refuse(w.taps[tap]) end
			watch()
			watch()
			for _, tap in ipairs(Life.TAPS) do
				local name = Life.NAMES[tap]
				local level = tap == "mouse" and "warn" or "error"
				helpers.assert_eq(w.logged(level, "Keymap " .. name
					.. " event tap stays disabled (its start did not commit)"), 1, name)
				helpers.assert_eq(w.logged("warn", "macOS disabled the " .. name)
					+ w.logged("debug", "macOS disabled the " .. name), 1, name)
			end
			helpers.assert_eq(w.logged("error", "eventtap start"), 0, "retries stay silent")
			helpers.assert_eq(w.keymap.taps_down(), { "keyDown", "loopbackKeyUp", "flagsChanged" })
		end)
	end)

	it("does not count a key outage as over while the tap stays down", function()
		Life.started(function(w)
			local exposures = 0
			require("core.logger.engine.keystroke_integrity").note_exposure = function() exposures = exposures + 1 end
			w.type("ab")
			refuse(w.taps.keyDown)
			watch()
			watch()
			helpers.assert_eq({ exposures, w.state.buffer }, { 0, "ab" })
		end)
	end)

	it("says why the restart failed", function()
		for how, detail in pairs({ raises = "its start failed: revoked",
			unreadable = "its native state is unreadable" }) do
			Life.started(function(w)
				refuse(w.taps.keyDown, how)
				watch()
				helpers.assert_eq(w.logged("error", "stays disabled (" .. detail .. ")"), 1, how)
			end)
		end
		for member, value in pairs({ start = false }) do
			Life.started(function(w)
				w.taps.keyDown.enabled = false
				w.taps.keyDown[member] = value or nil
				watch()
				watch()
				helpers.assert_eq(w.logged("error", "stays disabled (the tap cannot be started)"), 1)
				helpers.assert_eq(w.logged("error", "cannot be started."), 0)
			end)
		end
	end)

	it("stays silent about probes of a tap already named down", function()
		for _, probe in ipairs({ "absent", "raises" }) do
			Life.started(function(w)
				refuse(w.taps.keyDown)
				watch()
				w.clear()
				w.taps.keyDown.isEnabled = probe == "raises" and function() error("gone") end or nil
				watch()
				helpers.assert_eq(w.logged("error", "Keymap keyDown"), 0, probe)
			end)
		end
	end)

end)

helpers.describe("watchdog outage end", function()
	it("pairs the outage with one recovery line, by either way back", function()
		for _, revive in ipairs({ function(tap) tap.enabled = true end,
			function(tap) tap.start = nil tap.enabled = false end }) do
			Life.started(function(w)
				local tap = w.taps.keyDown
				refuse(tap)
				watch()
				revive(tap)
				if not tap.enabled then tap.start = function(self) self.enabled = true return self end end
				w.type("ab")
				local by_hand = tap.enabled
				watch()
				watch()
				helpers.assert_eq(w.logged("info", "Keymap keyDown event tap re-enabled after its outage."), 1)
				helpers.assert_eq(w.keymap.taps_down(), nil)
				helpers.assert_eq(w.state.buffer, by_hand and "ab" or "")
			end)
		end
	end)

	it("stops watching an outage once, when the engine stops", function()
		Life.started(function(w)
			refuse(w.taps.keyDown)
			watch()
			w.keymap.stop()
			w.keymap.stop()
			helpers.assert_eq(w.logged("info", "outage no longer watched"), 1)
		end)
	end)

	it("closes an outage as watched again when the engine restarts its taps", function()
		Life.started(function(w)
			w.taps.keyDown.enabled = false
			w.taps.keyDown.start = function(self) return self end
			watch()
			w.taps.keyDown.start = function(self) self.enabled = true return self end
			helpers.assert_eq(w.keymap.start(), true)
			helpers.assert_eq(w.keymap.taps_down(), nil)
			helpers.assert_eq(w.logged("info", "event tap outage no longer watched"), 1)
		end)
	end)
end)
