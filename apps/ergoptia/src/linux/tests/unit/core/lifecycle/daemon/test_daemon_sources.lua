--- tests/unit/core/lifecycle/daemon/test_daemon_sources.lua

--- ==============================================================================
--- MODULE: The Desktop Sources The Daemon Binds
--- DESCRIPTION:
--- What the daemon hands the metrics, the layout, the sequences, the focus and
--- the speed readouts, and what it says when a session lacks a source.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local function i18n() return require("core.i18n.engine.i18n") end

local function with(names, facts, body, prepare)
	facts.prepare = Optional.with(names, prepare)
	World.ready(facts, body)
end

local function bound(world)
	world.system = {}
	local port = { bind_desktop_source = function(...) world.system.desktop = { ... } end,
		tick = function() end, observe_desktop = function() end }
	world.optional["metrics.engine.system.metrics"] = port
	package.loaded["gestures.adapters.workspace_switcher"] = { current_workspace_source = function(now)
		world.fallback_clock = now
		return world.workspace, "no compositor"
	end }
end

local function args(world, name) return world.called(name)[1] end

helpers.describe("the metrics sources", function()
	helpers.it("are bound with the clock, and nothing is reported missing", function()
		local sources = { pointer = "ptr", desktop = "desk", topology = "topo" }
		with({ "window" }, { sources = sources }, function(world)
			local clock = require("core.logger.engine.monotonic").now_ms
			helpers.assert_eq(args(world, "keys.bind_pointer_position"), { "ptr", clock })
			helpers.assert_eq(world.system.desktop, { "desk" })
			helpers.assert_eq(args(world, "topology_metrics.bind_topology_source"), { "topo" })
			helpers.assert_eq(args(world, "tap_click_sources.bind")[2], clock)
			helpers.assert_eq(world.count("window.use_native_x11"), 1)
			helpers.assert_eq(world.logged("warn", "Metrics:"), false)
			helpers.assert_eq(world.logged("info", "Metrics:"), false)
		end, bound)
	end)

	helpers.it("name each missing one, a fault on X11 and a limit on Wayland", function()
		for wayland, level in pairs({ [false] = "warn", [true] = "info" }) do
			with({}, { wayland = wayland }, function(world)
				helpers.assert_eq(args(world, "keys.bind_pointer_position"),
					{ [3] = "platform_reason.pointer_distance_needs_cursor_position" })
				helpers.assert_eq(world.system.desktop, { [2] = "platform_reason.desktop_changes_need_workspace_interface" })
				helpers.assert_eq(args(world, "topology_metrics.bind_topology_source"),
					{ [2] = "platform_reason.window_topology_needs_x11" })
				helpers.assert_true(world.logged(level, "pointer distance is not measured"))
				helpers.assert_true(world.logged(level, "window topology is not measured"))
				helpers.assert_true(world.logged("warn", "desktop changes are not measured"))
				helpers.assert_true(world.logged("warn", "no workspace interface: no compositor)"))
				helpers.assert_eq(world.fallback_clock, require("core.logger.engine.monotonic").now_ms)
			end, bound)
		end
	end)

	helpers.it("take the compositor's workspace when the window source has none", function()
		with({}, { workspace = "sway" }, function(world)
			helpers.assert_eq(world.system.desktop, { "sway" })
			helpers.assert_eq(world.logged("warn", "desktop changes are not measured"), false)
		end, bound)
	end)
end)

helpers.describe("the language of the tray", function()
	helpers.it("is loaded before the tray, with the magic key shown as typed", function()
		local seen = {}
		World.ready({ prepare = function(world)
			local real = i18n()
			package.loaded["core.i18n.engine.i18n"] = setmetatable({
				init = function() seen.init = true; seen.before_tray = world.count("boot.stage") end,
				set_display_provider = function(provider) seen.provider = provider end }, { __index = real })
		end }, function()
			helpers.assert_eq(seen.init, true)
			helpers.assert_eq(seen.before_tray, 4)
			helpers.assert_eq(seen.provider, package.loaded["hotstrings.engine.magic_key"].display_text)
		end)
	end)
end)

local function kde(facts, body)
	facts.wayland = true
	with({}, facts, body, function(world)
		package.loaded["core.ui.engine.display_server"].desktop_is = function(name) return name == world.desktop end
		package.loaded["layouts.engine.kde_layout_watch"] = { start = function(callback) world.kde = callback end }
	end)
end

helpers.describe("the sequences, the layout and the games", function()
	helpers.it("start the chord sequences over the daemon's own verdicts", function()
		with({ "shortcuts", "lifecycle", "gestures" }, { foreground = { appId = "editor", windowTitle = "w" } },
			function(world)
				local options = world.called("sequences_start.start")[1][1]
				helpers.assert_eq({ options.app(), options.dry_run, options.paused(), options.blocks_text(),
					options.enabled() }, { "editor", false, false, false, true })
				helpers.assert_eq(options.defer, package.loaded["core.events.loop"].defer)
				helpers.assert_true(options.gestures == package.loaded["gestures.engine.manager"])
				world.shortcuts_on = false
				helpers.assert_eq(options.enabled(), false)
			end)
		World.ready({ args = { "--device", "/d", "--config", "/c", "--dry-run" } }, function(world)
			local options = world.called("sequences_start.start")[1][1]
			helpers.assert_eq({ options.dry_run, options.enabled() }, { true, false })
		end)
	end)

	helpers.it("follow games: the chat notice and the native number row", function()
		with({ "lifecycle", "notifier" }, {}, function(world)
			world.game_options.notify("chat")
			helpers.assert_eq(world.called("notifier.send")[1], { "chat", { level = "info" } })
			helpers.assert_eq(world.number_row_gate() and true or false, false)
			world.gaming = true
			helpers.assert_eq(world.number_row_gate(), true)
			helpers.assert_eq(world.count("lifecycle.start"), 1)
		end)
		with({ "lifecycle" }, {}, function(world)
			world.game_options.notify("chat")
			helpers.assert_eq(world.crash, nil)
		end)
	end)

	helpers.it("starts the compositor's focus feed where there is one", function()
		with({ "window" }, {}, function(world)
			helpers.assert_eq(world.count("window.start_compositor_focus"), 1)
		end)
	end)

	helpers.it("restores the chosen layout, never in a dry run", function()
		local function registry(world)
			local port = package.loaded["layouts.engine.registry.registry"]
			for _, name in ipairs({ "restore_session_selection", "watch_session_reloads" }) do
				port[name] = function() Ports.note(world, "registry." .. name) end
			end
		end
		with({}, {}, function(world)
			helpers.assert_eq({ world.count("registry.restore_session_selection"),
				world.count("registry.watch_session_reloads") }, { 1, 1 })
		end, registry)
		with({}, { args = { "--device", "/d", "--config", "/c", "--dry-run" } }, function(world)
			helpers.assert_eq(world.count("registry.restore_session_selection"), 0)
		end, registry)
	end)

end)

helpers.describe("the sequences, the layout and the games (2)", function()
	helpers.it("resolves the keymap again when KDE switches layout", function()
		kde({ desktop = "kde" }, function(world)
			local hook = package.loaded["platform.input.keyboard_hook"]
			local applied, current
			hook.refresh_capture = function(layout, apply, still) applied, current = { layout, apply() }, still(); return true end
			world.forget()
			world.kde()
			helpers.assert_eq({ applied, current }, { { "qwerty", true }, true })
			helpers.assert_eq(world.called("layout.refresh")[1], {})
			helpers.assert_eq(world.logged("error", "KDE switched"), false)
			hook.refresh_capture = function(_, _, still)
				local layout = package.loaded["layouts.adapters.keyboard_layout"]
				local refresh = layout.refresh
				layout.refresh = function() end
				current = still()
				layout.refresh = refresh
				package.loaded["layouts.adapters.keyboard_layout"] = {}
				current = current or still()
				package.loaded["layouts.adapters.keyboard_layout"] = layout
				return false
			end
			world.kde()
			helpers.assert_eq(current, false, "a replaced layout owner is not current")
			helpers.assert_true(world.logged("error", "KDE switched to is not followed"))
		end)
	end)

	for name, facts in pairs({ ["on another desktop"] = { desktop = "gnome" },
		["with a keymap override"] = { desktop = "kde", args = { "--device", "/d", "--config", "/c", "--keymap", "/m" } } }) do
		helpers.it("watches no KDE layout " .. name, function()
			kde(facts, function(world) helpers.assert_eq(world.kde, nil) end)
		end)
	end

	helpers.it("says when the layout stays unread before the grab", function()
		local function unresolved(world)
			local layout = package.loaded["layouts.adapters.keyboard_layout"]
			local calls = 0
			layout.refresh_unless_current = function()
				calls = calls + 1
				return calls == 1
			end
			layout.is_ready = function() return world.layout_ready end
			package.loaded["core.ui.engine.component_status"] = { report = function(problem, ports)
				world.problem, world.problem_ports = problem, ports
				return true
			end }
		end
		with({}, {}, function(world)
			local problem = world.problem
			helpers.assert_true(world.logged("error", "Layout unresolved before the grab"))
			helpers.assert_eq(problem.code, "layout_unresolved")
			helpers.assert_eq(problem.title, i18n().get("startup.linux_layout_unresolved_label"))
			local label = i18n().get("menu.debug.report_bug"):gsub("^[^%w]*%s+", "")
			helpers.assert_eq(problem.body,
				(i18n().get("startup.linux_layout_unresolved_body"):gsub("{1}", function() return label end)))
			helpers.assert_eq(problem.active(), false)
			world.layout_ready = false
			helpers.assert_eq(problem.active(), true)
			helpers.assert_true(world.problem_ports.notifier == package.loaded["platform.system.notifier"])
		end, function(world)
			world.optional["core.i18n.engine.i18n"] = i18n()
			unresolved(world)
		end)
		with({}, {}, function(world)
			helpers.assert_eq(world.problem, nil, "no translations, no notice")
		end, unresolved)
	end)
end)

local NAMES = { "metrics.ui.wpm.widget", "metrics.ui.wpm.tray_readout" }

local function readouts(world)
	world.ticks = {}
	for _, name in ipairs(NAMES) do
		local short = name:match("[^%.]+$")
		local port = {
			restore = function() Ports.note(world, short .. ".restore"); if world.restore_fails then error("no state") end end,
			tick = function(live, seconds, paused)
				world.ticks[#world.ticks + 1] = { short, live, seconds, paused }
				if world.tick_fails then error("no surface") end
			end,
			stop = function() Ports.note(world, short .. ".stop") end,
			observe_pointer = function(kind, value, seconds) world.pointer = { kind, value, seconds } end,
		}
		package.loaded[name], world.optional[name] = port, port
	end
end

local TRAY = { "--device", "/d", "--config", "/c", "--tray" }

helpers.describe("the speed readouts", function()
	helpers.it("are restored, the tray one only with a tray", function()
		with({ "tray_icon", "menu_builder" }, { args = TRAY }, function(world)
			helpers.assert_eq({ world.count("widget.restore"), world.count("tray_readout.restore") }, { 1, 1 })
			helpers.assert_eq(world.logged("error", "state could not be restored"), false)
		end, readouts)
		with({}, {}, function(world)
			helpers.assert_eq({ world.count("widget.restore"), world.count("tray_readout.restore") }, { 1, 0 })
		end, readouts)
		with({ "tray_icon", "menu_builder" }, { args = TRAY, restore_fails = true }, function(world)
			helpers.assert_true(world.logged("error", "WPM widget state could not be restored: "))
			helpers.assert_true(world.logged("error", "WPM tray readout state could not be restored: "))
		end, readouts)
	end)

	helpers.it("tick with the live speed, seconds and the pause", function()
		with({}, {}, function(world)
			world.tick()
			helpers.assert_eq(world.ticks, { { "widget", { wpm = 1 }, world.now / 1000, false },
				{ "tray_readout", { wpm = 1 }, world.now / 1000, false } })
			world.script.toggle_pause()
			world.ticks = {}
			world.tick()
			helpers.assert_eq({ world.ticks[1][4], world.ticks[2][4] }, { true, true })
		end, readouts)
	end)

	helpers.it("drop a readout that fails", function()
		with({}, { tick_fails = true }, function(world)
			world.tick(3)
			helpers.assert_eq(#world.ticks, 2, "each is asked once")
			helpers.assert_eq(world.count("widget.stop"), 1)
		end, readouts)
	end)

	helpers.it("watch the pointer's moves in seconds", function()
		with({}, {}, function(world)
			world.cb.onPointerEvent("motion", 0, 3, "src", 5)
			helpers.assert_eq(world.pointer, { "motion", 3, world.now / 1000 })
		end, readouts)
	end)
end)

local function event(world, kind, value) world.cb.onPointerEvent(kind, 1, value or 1, "src", 7) end

helpers.describe("the pointer", function()
	helpers.it("counts its events, and ends CapsWord on the ones that leave the keyboard", function()
		with({ "shortcuts", "prediction" }, { caps_word = true }, function(world)
			world.forget()
			event(world, "motion", 4)
			helpers.assert_eq(world.called("keys.record_pointer")[1], { "motion", 1, 4, "src", 7 })
			helpers.assert_eq(world.called("shortcuts.caps_word_observe_touch")[1], { "motion", 1, 4, "src" })
			helpers.assert_eq(world.called("shortcuts.caps_word_observe_pointer_event")[1], { "motion", 1 })
			helpers.assert_eq(world.called("prediction.note_user_activity")[1], { "pointer motion" })
			event(world, "absolute_motion")
			helpers.assert_eq(world.count("keys.record_pointer"), 1, "a coordinate is no distance")
			helpers.assert_eq(world.called("prediction.note_user_activity")[2], { "pointer absolute_motion" })
			event(world, "motion", 0)
			event(world, "press")
			helpers.assert_eq(world.count("prediction.note_user_activity"), 2, "no movement, no activity")
		end)
	end)

	for _, kind in ipairs({ "frame", "reset", "dropped", "contact" }) do
		helpers.it("counts a " .. kind .. " report without ending anything", function()
			with({ "shortcuts", "prediction" }, { caps_word = true }, function(world)
				world.forget()
				event(world, kind)
				helpers.assert_eq(world.count("keys.record_pointer"), 1)
				helpers.assert_eq(world.count("shortcuts.caps_word_observe_pointer_event"), 0)
				helpers.assert_eq(world.count("prediction.note_user_activity"), 0)
			end)
		end)
	end

	helpers.it("leaves CapsWord alone while it is off", function()
		with({ "shortcuts" }, {}, function(world)
			event(world, "press")
			helpers.assert_eq(world.count("shortcuts.caps_word_observe_pointer_event"), 0)
		end)
	end)
end)
