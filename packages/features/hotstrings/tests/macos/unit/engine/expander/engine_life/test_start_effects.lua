--- tests/unit/hotstrings/engine/expander/engine_life/test_start_effects.lua

--- ==============================================================================
--- MODULE: What A Started Keymap Has Wired
--- DESCRIPTION:
--- The first window it knows, the action it acknowledged, the one-shot Shift
--- signal, the lock watch, the Accessibility grant, the latency sampling and the
--- layout emulation.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local Life = require("tests.support.hotstrings.worlds.tap_life_world")
local it = helpers.it

helpers.describe("start wiring", function()
	it("says it starts and that it started", function()
		World.with(function(w)
			w.keymap.start()
			helpers.assert_eq({ w.logged("start", "Starting keymap engine"), w.logged("success", "Keymap engine started.") },
				{ 1, 1 })
		end)
	end)

	it("takes the window it started in as known, and the current action as seen", function()
		World.with(function(w)
			w.tracking, w.generation = 4, 4
			w.keymap.start()
			helpers.assert_eq(w.asked("observe_action_epoch"), 1)
			w.clear()
			w.type("ab")
			w.run_timers()
			helpers.assert_eq({ w.state.buffer, w.asked("set_runtime_quarantined") }, { "ab", 0 })
		end)
	end)

	it("arms the one-shot Shift on its layer signal only", function()
		local listener
		World.with({ prepare = function()
			require("hotstrings.engine.expander.control_sentinels").set_listener = function(name, fn)
				if name == "keymap.one_shot_shift" then listener = fn end
			end
		end }, function(w)
			local armed = 0
			w.keymap.arm_one_shot_shift = function() armed = armed + 1 end
			w.keymap.start()
			local Sentinels = require("hotstrings.engine.expander.control_sentinels")
			listener("another signal")
			helpers.assert_eq(armed, 0)
			listener(Sentinels.ONE_SHOT_SHIFT)
			helpers.assert_eq(armed, 1)
		end)
	end)

	it("builds the one-shot Shift once", function()
		local built = 0
		local owner = { new = function()
			built = built + 1
			return { reset = function() end, disarm = function() end }
		end }
		World.with({ modules = { ["keyboard.adapters.one_shot_shift"] = owner } }, function(w)
			w.keymap.start()
			w.keymap.stop()
			w.keymap.start()
			helpers.assert_eq(built, 1)
		end)
	end)

end)

helpers.describe("start watches", function()
	it("forgets the last word at a lock, from the start on", function()
		local ended
		World.with({ prepare = function()
			require("core.events.wake_watcher").new = function(fn)
				ended = fn
				return { start = function() return true end, stop = function() return true end }
			end
		end }, function(w)
			w.keymap.start()
			w.type("hello ")
			helpers.assert_eq(w.keymap.last_typed_word(), "hello")
			ended()
			w.state.buffer = ""
			helpers.assert_eq(w.keymap.last_typed_word(), nil)
		end)
	end)

	it("forgets the text when Accessibility is granted back, while started only", function()
		Life.started(function(w)
			local Gate = require("keyboard.adapters.event_tap_gate")
			w.type("ab")
			Gate.close("test")
			Gate.open("test")
			helpers.assert_eq(w.state.buffer, "")
			w.keymap.stop()
			w.state.buffer = "cd"
			Gate.close("test")
			Gate.open("test")
			helpers.assert_eq(w.state.buffer, "cd")
		end)
	end)

	it("samples latency only while the log is at debug level", function()
		for _, debug_level in ipairs({ true, false }) do
			World.with(function(w)
				w.debug_level = debug_level
				w.keymap.start()
				helpers.assert_eq(require("core.logger.engine.perf").is_enabled(), debug_level)
				helpers.assert_eq(w.logged("info", "Perf sampling auto-enabled"), debug_level and 1 or 0)
			end)
		end
	end)
end)

helpers.describe("layout emulation start", function()
	it("starts the emulation and game mode once", function()
		local game = {}
		World.with({ prepare = function()
			require("layouts.engine.registry.emulation").start = function() return true end
			local GameChatMode = require("hotstrings.engine.expander.game_chat_mode")
			GameChatMode.init = function(ports) game[#game + 1] = ports end
			GameChatMode.start = function() game[#game + 1] = "started" end
			package.loaded["platform.system.game_chat_ports"] = { ports = function(given) return given end }
		end }, function(w)
			w.keymap.start_layout_emulation()
			helpers.assert_eq({ type(game[1].read_config), game[2] }, { "function", "started" })
			local line = debug.getinfo(1, "l").currentline + 1
			local ok, err = pcall(function() w.keymap.start_layout_emulation() end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err:find("test_start_effects.lua:" .. line .. ": the layout emulation is already started",
				1, true) ~= nil, true, err)
		end)
	end)
end)
