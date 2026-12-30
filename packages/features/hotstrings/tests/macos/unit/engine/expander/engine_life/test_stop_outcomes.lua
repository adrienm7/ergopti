--- tests/unit/hotstrings/engine/expander/engine_life/test_stop_outcomes.lua

--- ==============================================================================
--- MODULE: What Stopping The Keymap Answers
--- DESCRIPTION:
--- A stop succeeds only when every owner stopped; each one that did not is
--- named, and a stopped keymap keeps nothing of the text or the context.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local Life = require("tests.support.hotstrings.worlds.tap_life_world")
local it = helpers.it

local DONE, INCOMPLETE = "Keymap engine stopped.", "Keymap engine teardown remains incomplete and retryable."

local function mailbox() return require("diagnostics.engine.hid_diagnostic_mailbox") end

--- Stops a started keymap after `arrange(w)`; `line` names the owner that failed.
local function fails(arrange, line, teardown)
	Life.started(function(w)
		arrange(w)
		helpers.assert_eq(w.keymap.stop(teardown), false, line)
		helpers.assert_eq(w.logged("error", line), 1, line)
		helpers.assert_eq(w.logged("error", INCOMPLETE), 1, line)
		helpers.assert_eq(w.logged("success", DONE), 0, line)
	end)
end

helpers.describe("keymap stop", function()
	it("says it stops and that it stopped", function()
		Life.started(function(w)
			helpers.assert_eq(w.keymap.stop(), true)
			helpers.assert_eq({ w.logged("start", "Stopping keymap engine"), w.logged("success", DONE),
				w.logged("error", "") }, { 1, 1, 0 })
			helpers.assert_eq(w.utils_stops, 0, "window watchers survive a plain stop")
		end)
	end)

	it("fails when any one tap stays live, and keeps the diagnostic pump", function()
		for _, tap in ipairs(Life.TAPS) do
			fails(function(w) w.taps[tap].stop = function(self) return self end end,
				"pump retained because an event tap is still live")
		end
	end)

	it("says how a tap could not be stopped", function()
		fails(function(w) w.taps.mouse.stop = nil end, "Keymap mouse eventtap cannot be stopped.")
		fails(function(w) w.taps.flags.stop = function() error("held", 0) end end,
			"Keymap flagsChanged eventtap stop failed: held.")
		fails(function(w) w.taps.keyUp.stop = function(self) return self end end,
			"Keymap loopbackKeyUp eventtap stop did not commit.")
		fails(function(w) w.taps.keyDown.stop = function(self) return self end end,
			"Keymap keyDown eventtap stop did not commit.")
	end)

	it("fails when the AI reset or its Escape trap does not commit", function()
		fails(function(w) w.answers.reset_for_teardown = false end, "LLM teardown reset did not commit")
		fails(function(w) w.answers.stop = false end, "LLM Escape-trap teardown did not commit")
	end)

	it("tears the window watchers down only on request, and says if they stay", function()
		Life.started(function(w)
			helpers.assert_eq(w.keymap.stop(true), true)
			helpers.assert_eq(w.utils_stops, 1)
		end)
		fails(function(w) w.utils_stop = false end, "Ignored-window teardown did not settle", true)
	end)

end)

helpers.describe("keymap stop owners", function()
	it("fails when the action listener stays registered", function()
		for _, answer in ipairs({ function() return false end, function() error("busy") end }) do
			fails(function(w) w.synthetic.unregister_action_listener = answer end,
				"action-listener stop did not commit")
		end
	end)

	it("fails when a reconciliation timer cannot be canceled", function()
		fails(function(w)
			w.pointer("leftMouseDown", { status = "unreadable" })
			w.cancel_refused = true
		end, "Context-reconcile timer teardown remains incomplete and retryable.")
	end)

	it("stops the diagnostic pump it started, once", function()
		Life.started(function(w)
			local stops = 0
			mailbox().is_running = function() return false end
			mailbox().stop = function() stops = stops + 1 return true end
			w.keymap.stop()
			w.keymap.stop()
			helpers.assert_eq(stops, 1)
		end)
	end)

	it("keeps the taps while a held submit key cannot be released", function()
		Life.started(function(w)
			local Replay = require("hotstrings.engine.expander.terminator_replay")
			local reason
			Replay.flush_now = function(why) reason = why end
			Replay.is_settled = function() return false end
			helpers.assert_eq(w.keymap.stop(), false)
			helpers.assert_eq(reason, "keymap engine stopping")
			helpers.assert_eq(w.logged("error", "Pending terminator teardown did not commit"), 1)
			helpers.assert_eq(w.taps.keyDown.enabled, true)
		end)
	end)

	it("says when the lock watcher stays", function()
		World.with({ prepare = function()
			require("core.events.wake_watcher").new = function()
				return { start = function() return true end, stop = function() return false end }
			end
		end }, function(w)
			w.keymap.start()
			w.keymap.stop()
			helpers.assert_eq(w.logged("error", "The lock and sleep watcher did not stop"), 1)
		end)
	end)
end)

helpers.describe("stopped keymap", function()
	it("keeps nothing of the text, its context or what was captured", function()
		Life.started(function(w)
			w.type("ab")
			w.state.llm_private_mark = "a"
			w.state.start_is_word_boundary, w.state.start_is_line_start = true, true
			local lifecycle = w.keymap.current_hotstring_lifecycle()
			w.keymap.stop()
			helpers.assert_eq({ w.state.buffer, w.state.llm_buffer, w.state.llm_private_mark }, { "", "", "" })
			helpers.assert_eq({ w.state.start_is_word_boundary, w.state.start_is_line_start }, { false, false })
			helpers.assert_eq(rawequal(w.keymap.current_hotstring_lifecycle(), lifecycle), false)
		end)
	end)

	it("stops the template runtime, the one-shot Shift and the copy watch", function()
		local heard = {}
		local owner = { new = function()
			return { reset = function() heard.shift = true end, disarm = function() end }
		end }
		World.with({ modules = { ["keyboard.adapters.one_shot_shift"] = owner }, prepare = function()
			require("hotstrings.engine.template.runtime").stop = function(why) heard.template = why end
			local TapCopy = require("hotstrings.engine.expander.tap_copy")
			local new = TapCopy.new
			TapCopy.new = function(ports)
				local watch = new(ports)
				watch.stop = function() heard.copy = true end
				return watch
			end
		end }, function(w)
			w.keymap.start()
			w.keymap.stop()
			helpers.assert_eq(heard, { template = "driver_stopped", shift = true, copy = true })
		end)
	end)

	it("owes no preview and reports no earlier lost context after a restart", function()
		Life.started(function(w)
			w.epoch = {}
			w.pointer("leftMouseDown", { status = "unreadable" })
			w.answers.is_runtime_available = false
			w.type("a")
			w.answers.is_runtime_available = true
			w.keymap.stop()
			w.keymap.start()
			w.clear()
			w.listener(w.epoch)
			helpers.assert_eq(w.asked("update_preview"), 0)
		end)
	end)

	it("reports the next lost context as missed keys, at once", function()
		Life.started(function(w)
			w.generation, w.ignored = 1, true
			w.down(0, "a")
			w.ignored = false
			w.keymap.stop()
			w.tracking = 1
			w.keymap.start()
			w.clear()
			Life.watch()
			w.run_timers()
			w.down(0, "b")
			w.run_timers()
			helpers.assert_eq(w.asked("reconcile_observation_gap") + w.asked("reset_quarantined_context"), 0)
		end)
	end)
end)
