--- tests/unit/metrics/engine/capture_engine/test_engine_ports.lua

--- What the engine names, records and recovers from around its native ports:
--- shortcuts, synthetic text, live statistics, watchers and startup owners.
local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.engine_ports_world")

--- A browser application whose window watchers follow the script.
local function browser(world, script)
	local function watcher(name)
		local made = { stops = 0 }
		function made.start() return not script[name .. "_start_refused"] end
		function made.stop() made.stops = made.stops + 1; return not script[name .. "_stop_refused"] end
		script[#script + 1] = made
		return made
	end
	local app = { pid = function() return 7 end }
	app.newWatcher = function(_, callback) script.app_changed = callback; return watcher("window") end
	world.hs.window.focusedWindow = function()
		return { application = function() return script.other_app or app end, id = function() return 1 end,
			newWatcher = function() return watcher("title") end }
	end
	return app
end

helpers.describe("engine: shortcut names", function()
	helpers.it("names every special key of a shortcut", function()
		World.run(function(w)
			w.start()
			local names = { [36] = "Enter", [48] = "Tab", [49] = "Space", [51] = "Backspace", [53] = "Escape",
				[122] = "F1", [120] = "F2", [99] = "F3", [118] = "F4", [96] = "F5", [97] = "F6", [98] = "F7",
				[100] = "F8", [101] = "F9", [109] = "F10", [103] = "F11", [111] = "F12", [79] = "F18" }
			for code, name in pairs(names) do
				w.shortcuts = {}
				w.key(code, "", { cmd = true })
				helpers.assert_eq(w.shortcuts, { "Cmd+" .. name }, name)
			end
		end)
	end)

	helpers.it("reads a clipboard shortcut from the key without its modifiers", function()
		World.run(function(w)
			w.start()
			w.key(8, "\3", { cmd = true }, "c")
			helpers.assert_eq(w.clipboard, { "clipboard_copy" })
		end)
	end)
end)

helpers.describe("engine: trigger candidates and replay fences", function()
	helpers.it("hands a navigation key to the trigger candidate by its name", function()
		World.run(function(w)
			w.start()
			w.state.trigger_roi = {}
			w.key(123, "")
			helpers.assert_eq(w.roi[#w.roi], "key Left")
			w.key(121, "")
			helpers.assert_eq(w.roi[#w.roi], "key PageDown")
		end)
	end)

	helpers.it("samples the candidate under an unknown application when none is named", function()
		World.run(function(w)
			w.start()
			w.state.trigger_roi = {}
			w.state.active_app_name = nil
			w.tick()
			local sampled = false
			for _, line in ipairs(w.roi) do sampled = sampled or line == "tick Unknown" end
			helpers.assert_true(sampled, table.concat(w.roi, ", "))
		end)
	end)

	helpers.it("swallows an event its replay fence took over and drops the candidate", function()
		World.run(function(w)
			local provenance = require("diagnostics.adapters.event_provenance")
			w.start()
			w.state.trigger_roi = {}
			local replay = {}
			provenance.classify_with_fence = function()
				return nil, nil, { consume_original = true, events = replay }
			end
			local consumed, events = w.key(0, "a")
			helpers.assert_eq(consumed, true)
			helpers.assert_true(rawequal(events, replay))
			helpers.assert_eq(w.roi, { "discard" })
			helpers.assert_eq(#w.state.buffer_events, 0)
		end)
	end)
end)

helpers.describe("engine: action boundaries and foreign events", function()
	helpers.it("measures the next delay from an action's hand-off", function()
		World.run(function(w)
			local synthetic = require("platform.input.synthetic_input")
			w.start()
			w.key(0, "a")
			w.now = w.now + 1000
			local epoch, handoff = {}, w.now
			synthetic.current_action_epoch = function() return epoch, handoff end
			w.now = w.now + 50
			w.key(0, "b")
			helpers.assert_eq(w.state.buffer_events[#w.state.buffer_events][2], 50)
		end)
	end)

	helpers.it("drops the trigger candidate on a replayed or unreadable event", function()
		World.run(function(w)
			local provenance = require("diagnostics.adapters.event_provenance")
			w.start()
			w.state.trigger_roi = {}
			for index, answer in ipairs({ { {} }, { [2] = provenance.STATUS_UNREADABLE } }) do
				w.roi = {}
				provenance.classify_with_fence = function() return answer[1], answer[2] end
				w.key(0, "a")
				helpers.assert_eq(w.roi[1], "discard", tostring(index))
			end
		end)
	end)
end)

helpers.describe("engine: typed text and live statistics", function()
	helpers.it("still stores a keystroke whose text is not valid UTF-8", function()
		World.run(function(w)
			w.start()
			w.key(0, "\255")
			helpers.assert_eq(#w.state.buffer_events, 1)
			helpers.assert_eq(w.state.buffer_events[1][1], "\255")
		end)
	end)

	helpers.it("warns only when handling a key raised", function()
		World.run(function(w)
			w.start()
			w.key(0, "a")
			helpers.assert_eq(w.logged("Keyboard lock avoidance"), false)
			w.log.log_shortcut = function() error("store broke") end
			helpers.assert_eq(w.key(48, "", { cmd = true }), false)
			helpers.assert_true(w.logged("Keyboard lock avoidance"), table.concat(w.lines, "\n"))
		end)
	end)

	helpers.it("starts with no source variant and a rate from the second key on", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.engine.get_live_stats().source_variant, "none")
			w.key(0, "a")
			w.now = w.now + 200
			w.key(0, "b")
			helpers.assert_true(w.engine.get_live_stats().wpm > 0, "two keys give a typing rate")
		end)
	end)

	helpers.it("records a synthetic text that only deletes one character", function()
		World.run(function(w)
			w.start()
			w.engine.notify_synthetic("", "hotstring", 1)
			w.drain()
			helpers.assert_eq(w.engine.get_live_stats().source, "hotstring")
			local stored = {}
			for _, event in ipairs(w.flushes[#w.flushes].events) do stored[#stored + 1] = event[1] end
			helpers.assert_eq(stored, { "[BS]" })
		end)
	end)

	helpers.it("counts the pause before the first word from the engine start", function()
		World.run(function(w)
			w.now = 2000000000
			w.start()
			w.now = w.now + 500
			w.key(0, "a")
			helpers.assert_eq(w.state.current_session_pause, 500)
		end)
	end)
end)

helpers.describe("engine: browser window watchers", function()
	helpers.it("keeps a watcher whose stop was refused and does not replace it", function()
		World.run(function(w)
			w.start()
			local script = {}
			w.activate("Safari", browser(w, script))
			local made = #script
			script.title_stop_refused = true
			w.activate("Notes", nil)
			w.activate("Safari", browser(w, script))
			helpers.assert_true(w.logged("Browser window watcher stop failed"), table.concat(w.lines, "\n"))
			helpers.assert_eq(#script, made)
		end)
	end)

	helpers.it("watches no window of another application", function()
		World.run(function(w)
			w.start()
			local script = { other_app = { pid = function() return 99 end } }
			w.activate("Safari", browser(w, script))
			helpers.assert_eq(#script, 1, "only the application watcher")
		end)
	end)

	helpers.it("says which watcher refused to start", function()
		for _, name in ipairs({ "title", "window" }) do
			World.run(function(w)
				w.start()
				w.activate("Safari", browser(w, { [name .. "_start_refused"] = true }))
				local kind = name == "title" and "browser title watcher" or "browser window watcher"
				helpers.assert_true(w.logged(kind .. " start refused"), table.concat(w.lines, "\n"))
			end)
		end
	end)

	helpers.it("reports only a title rebind that failed", function()
		World.run(function(w)
			w.start()
			local script = {}
			w.activate("Safari", browser(w, script))
			script.app_changed()
			helpers.assert_eq(w.logged("Browser title watcher rebind failed"), false)
			w.hs.window.focusedWindow = function() error("window gone") end
			script.app_changed()
			helpers.assert_true(w.logged("Browser title watcher rebind failed"), table.concat(w.lines, "\n"))
		end)
	end)
end)
