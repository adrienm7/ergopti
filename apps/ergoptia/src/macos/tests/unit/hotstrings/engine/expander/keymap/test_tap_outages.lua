--- tests/unit/hotstrings/engine/expander/keymap/test_tap_outages.lua

--- ==============================================================================
--- MODULE: Keymap Tap And Watchdog Outages
--- DESCRIPTION:
--- A tap macOS refuses or disables, and a watchdog timer it cannot read: what
--- the keymap answers, what it logs, and what it says once the watch ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local TAPS = { "keyDown", "keyUp", "flags", "mouse" }
local NAMES = { keyDown = "keyDown", keyUp = "loopbackKeyUp", flags = "flagsChanged", mouse = "mouse" }

--- Runs the started keymap's one-second watchdog once.
local function watch(w)
	local timers = hs.timer.__timers
	for index = #timers, 1, -1 do
		if timers[index].delay == 1 and timers[index].running then return timers[index].fn() end
	end
	error("no watchdog is running")
end

--- Makes one native tap ignore every start, from disabled.
local function refuse(tap)
	tap.enabled = false
	tap.start = function(self) return self end
end

helpers.describe("keymap tap failures", function()
	it("names the tap it cannot verify or start", function()
		World.with(function(w)
			w.taps.keyDown.isEnabled = nil
			local states = w.keymap.tap_states().taps
			helpers.assert_eq(states[1].state, "unreadable")
			helpers.assert_eq(w.logged("error", "Keymap keyDown eventtap has no verifiable native state."), 1)
		end)
		World.with(function(w)
			w.taps.keyDown.start = nil
			helpers.assert_eq(w.keymap.start(), false)
			helpers.assert_eq(w.logged("error", "Keymap keyDown eventtap cannot be started."), 1)
		end)
		World.with(function(w)
			refuse(w.taps.keyUp)
			helpers.assert_eq(w.keymap.start(), false)
			helpers.assert_eq(w.logged("error", "Keymap loopbackKeyUp eventtap start did not commit."), 1)
		end)
		World.with(function(w)
			w.taps.flags.isEnabled = function() error("probe") end
			w.keymap.start()
			helpers.assert_eq(w.logged("error", "Keymap flagsChanged eventtap state probe failed") > 0, true)
			helpers.assert_eq(w.logged("error", "Keymap  eventtap"), 0, "every probe names its tap")
		end)
	end)

	it("says why a disabled tap could not restart, then that it stopped watching it", function()
		World.with(function(w)
			assert(w.keymap.start() == true)
			for _, name in ipairs(TAPS) do
				w.taps[name].enabled = false
				w.taps[name].start = function() error("revoked") end
			end
			watch(w)
			helpers.assert_eq(w.logged("error", "Keymap keyDown event tap stays disabled (its start failed: "), 1)
			w.keymap.stop()
			for _, name in ipairs(TAPS) do
				helpers.assert_eq(w.logged("info", "Keymap " .. NAMES[name]
					.. " event tap outage no longer watched: the keymap engine stopped."), 1, name)
			end
		end)
	end)

	it("closes the key pairing with the outage as its reason", function()
		local reasons = {}
		World.with({ prepare = function()
			require("core.logger.engine.key_event_health").note_transition = function(reason)
				reasons[#reasons + 1] = reason
			end
		end }, function(w)
			assert(w.keymap.start() == true)
			w.taps.keyUp.enabled = false
			watch(w)
			helpers.assert_eq(reasons, { "a keymap event-tap outage" })
		end)
	end)
end)

helpers.describe("keymap watchdog and teardown", function()
	it("trusts neither the start nor the stop of a timer whose state it cannot read", function()
		World.with({ prepare = function(hs_stub, w)
			w.native_new = hs_stub.timer.new
			hs_stub.timer.new = function(delay, fn)
				if delay ~= 1 then return w.native_new(delay, fn) end
				return { running = "yes", start = function() end, stop = function() end }
			end
		end }, function(w)
			local started = w.keymap.start()
			local stopped = w.keymap.stop()
			hs.timer.new = w.native_new
			helpers.assert_eq({ started, stopped }, { false, false })
		end)
	end)

	it("keeps the diagnostic pump while the mouse tap stays live", function()
		World.with(function(w)
			assert(w.keymap.start() == true)
			w.taps.mouse.stop = function(self) return self end
			helpers.assert_eq(w.keymap.stop(), false)
			helpers.assert_eq(w.logged("error", "pump retained because an event tap is still live"), 1)
		end)
	end)

	it("reports a diagnostic pump that did not stop", function()
		World.with(function(w)
			assert(w.keymap.start() == true)
			require("diagnostics.engine.hid_diagnostic_mailbox").stop = function() return false end
			helpers.assert_eq(w.keymap.stop(), false)
			helpers.assert_eq(w.logged("error", "HID diagnostic pump teardown did not commit"), 1)
		end)
	end)
end)

helpers.describe("keymap collaborators", function()
	it("times and configures the copy watch from the deployed remapper", function()
		local ports, config, loader
		local engine, generator = {}, {}
		World.with({ modules = { ["keyboard.engine"] = engine, ["keyboard.engine.runtime.generator"] = generator },
			prepare = function()
				local CopyCheck = require("tap_hold.engine.copy_check")
				local new = CopyCheck.new
				CopyCheck.new = function(given) ports = given return new(given) end
				package.loaded["tap_hold.engine.deployed_tap"] = function(load)
					loader = load
					config = function() end
					return config
				end
			end }, function(w)
			assert(w.keymap.start() == true)
			ports.after(500, function() end)
			helpers.assert_eq(w.timers[#w.timers].delay, 0.5)
			local first, second = loader()
			helpers.assert_eq(first == engine and second == generator, true)
			-- An engine that could not load is not asked for again at each copy.
			package.loaded["keyboard.engine"], package.loaded["keyboard.engine.runtime.generator"] = nil, nil
			helpers.assert_eq({ loader() }, {})
			helpers.assert_eq({ package.loaded["keyboard.engine"], package.loaded["keyboard.engine.runtime.generator"] }, {})
		end)
	end)

	it("lets the layout emulation type only while unpaused and outside game mode", function()
		local emulation, on = nil, true
		World.with({ prepare = function()
			require("layouts.engine.registry.emulation").start = function(options) emulation = options return true end
			local GameChatMode = require("hotstrings.engine.expander.game_chat_mode")
			GameChatMode.init, GameChatMode.start = function() end, function() end
			GameChatMode.ergopti_on = function() return on end
			package.loaded["platform.system.game_chat_ports"] = { ports = function() return {} end }
		end }, function(w)
			helpers.assert_eq(w.keymap.start_layout_emulation(), true)
			helpers.assert_eq(emulation.is_paused(), false)
			on = false
			helpers.assert_eq(emulation.is_paused(), true)
			on = true
			w.keymap.pause_processing()
			helpers.assert_eq(emulation.is_paused(), true)
			w.state.buffer = "typed"
			helpers.assert_eq(emulation.typed_text(), "typed")
		end)
	end)
end)
