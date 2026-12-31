--- tests/unit/metrics/engine/capture_engine/test_layout_and_lifecycle_reports.lua

--- ==============================================================================
--- MODULE: Layout Reports and Lifecycle Observer Doubts
--- DESCRIPTION:
--- Without these, an observer is told that nothing is paused while the pause is
--- beginning, or the log cannot tell which layout the rows will name.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.engine_ports_world")

local CLOCK = "shortcuts.adapters.physical_observation_clock"
local EXPANDER = "hotstrings.engine.expander"

helpers.describe("engine: layout and expander reports", function()
	helpers.it("says which layout the next rows name, and whether the expander can be asked", function()
		World.run(function(w)
			local lines, changed = {}, nil
			package.loaded["core.logger.engine.logger"].debug = function(_, message, ...)
				lines[#lines + 1] = string.format(message, ...)
			end
			package.loaded["layouts.adapters.input_source_broker"].subscribe = function(_, callback)
				changed = callback
				return true
			end
			w.hs.keycodes.currentLayout = function() return "French" end
			for _, case in ipairs({ { true, "Keymap module not available — shift side will be 'none'." },
				{ {}, "Keymap module cached for shift-side detection." } }) do
				helpers.with_stub_scope({ EXPANDER }, function()
					package.loaded[EXPANDER], lines = case[1], {}
					helpers.assert_eq(w.engine.start({ is_paused = function() return false end }), true)
					helpers.assert_eq(lines[1], case[2])
					w.engine.stop()
				end)
			end
			changed()
			helpers.assert_eq(lines[#lines], "Layout cache refreshed: French.")
		end)
	end)
end)

helpers.describe("engine: names it goes by", function()
	helpers.it("listens to the layout under one name it also leaves with, and logs as keystats", function()
		World.run(function(w)
			local broker, names, sources = package.loaded["layouts.adapters.input_source_broker"], {}, {}
			broker.subscribe = function(name) names[#names + 1] = name; return true end
			broker.unsubscribe = function(name) names[#names + 1] = name; return true end
			package.loaded["core.logger.engine.logger"].success = function(source) sources[#sources + 1] = source end
			w.engine.start({ is_paused = function() return false end })
			w.engine.stop()
			helpers.assert_eq({ names, sources }, { { "metrics.engine", "metrics.engine" }, { "keystats", "keystats" } })
		end)
	end)

	helpers.it("names every key that moves the insertion point to the trigger statistics", function()
		World.run(function(w)
			w.start()
			w.state.trigger_roi = {}
			for code, name in pairs({ [123] = "Left", [124] = "Right", [125] = "Down", [126] = "Up", [117] = "Delete",
				[115] = "Home", [119] = "End", [116] = "PageUp", [121] = "PageDown" }) do
				w.roi = {}
				w.key(code, "")
				helpers.assert_eq(w.roi, { "key " .. name })
			end
		end)
	end)

	helpers.it("takes the default of every preference from the shared manifest", function()
		World.run(function()
			local KEY = require("settings.engine.keys").KEY
			local expected = { keystats_enabled = "METRICS_ENABLED", keystats_disabled_apps = "METRICS_DISABLED_APPS",
				keystats_menubar_wpm = "METRICS_WPM_MENUBAR_VISIBLE", keystats_menubar_colors = "METRICS_WPM_MENUBAR_COLORS",
				keystats_float_wpm = "METRICS_WPM_WIDGET_VISIBLE", keystats_float_graph = "METRICS_WPM_WIDGET_GRAPH",
				keystats_float_colors = "METRICS_WPM_WIDGET_COLORS",
				keystats_private_filter_enabled = "METRICS_PRIVATE_FILTER_ENABLED",
				keystats_secure_filter_enabled = "METRICS_SECURE_FILTER_ENABLED",
				keystats_system_auth_filter_enabled = "METRICS_SYSTEM_AUTH_FILTER_ENABLED",
				keystats_never_clear = "METRICS_NEVER_CLEAR", keystats_idle_minutes = "METRICS_IDLE_MINUTES",
				keystats_goal_minutes = "METRICS_GOAL_MINUTES" }
			for name, key in pairs(expected) do expected[name] = assert(KEY[key], key) end
			package.loaded["menu.engine.manifest_reader"].default_for = function(key) return key end
			package.loaded["metrics.engine.capture.physical_accounting_mode"] = nil
			package.loaded["metrics.engine.init"] = nil
			helpers.assert_eq(require("metrics.engine.init").DEFAULT_STATE, expected)
		end)
	end)

	helpers.it("lends a purge the owners of the history as soon as it loads", function()
		local PURGE, HOST = "metrics.engine.journal.purge_copy", "metrics.adapters.transfer_host"
		helpers.with_stub_scope({ PURGE }, function()
			local lend
			package.loaded[PURGE] = { attach = function(ports) lend = ports end }
			World.run(function()
				local owners = {}
				package.loaded[HOST] = { purge_ports = function() return owners end }
				helpers.assert_true(rawequal(lend(), owners))
			end)
		end)
	end)
end)

helpers.describe("engine: lifecycle observer", function()
	--- Observes the engine once while the pause port follows the case.
	local function observe(w, control, answer)
		local records, owner, looks = {}, {}, 0
		control.is_pause_transition_pending = function() looks = looks + 1; return answer(looks) end
		w.state.is_enabled = true
		local token = w.engine.bind_physical_lifecycle_observer(owner, 8, function(row)
			records[#records + 1] = row
			return true
		end, nil, true)
		helpers.assert_eq(w.engine.unbind_physical_lifecycle_observer(owner, token), true)
		return records[2]
	end

	helpers.it("vouches for nothing when the pause or the engine changes during the look", function()
		World.run(function(w)
			helpers.with_stub_scope({ CLOCK }, function()
				local at = 0
				package.loaded[CLOCK] = { now = function() at = at + 1; return at end }
				local control = { is_paused = function() return false end,
					is_pause_transition_pending = function() return false end }
				helpers.assert_eq(w.engine.start(control), true)
				local cases = {
					{ "nothing changes", function() return false end, "observed" },
					{ "a pause begins", function(look) return look > 1 end, "unknown" },
					{ "the engine is turned off", function(look)
						w.state.is_enabled = look < 2
						return false
					end, "unknown" },
				}
				for _, case in ipairs(cases) do
					local row = observe(w, control, case[2])
					helpers.assert_eq({ row.stage, row.qualification }, { "observed", case[3] }, case[1])
				end
			end)
		end)
	end)
end)
