--- tests/unit/metrics/engine/synthetic/test_paste_not_logged_as_shortcut.lua

--- ==============================================================================
--- MODULE: Synthetic Paste Shortcut Provenance Guards
--- DESCRIPTION:
--- Drives the real keystats handle_key callback. A Cmd+V keyDown carrying a
--- real SyntheticInput tag must never reach shortcut persistence, even after a
--- different eventtap consumer claims the same tag first. An otherwise identical
--- untagged Cmd+V remains a genuine user shortcut and proves the sink is live.
--- The same callback feeds events_clipboard: physical Cmd+C and Cmd+V become
--- clipboard_copy, clipboard_paste and paste_burst rows, a tagged paste or a
--- paused one does not, and a paused copy lends no provenance to a later paste.
--- ==============================================================================

local helpers = require("tests.helpers")

local KEYCODE_V = 9


--- Loads and starts the production keystats with I/O boundaries in memory.
--- @return table fixture
local function load_fixture()
	local captured_handle = nil
	local shortcuts = {}
	local clipboard = {}
	local paused = { value = false }
	local context_state = nil
	local log_manager = {
		init = function() return true end,
		ensure_ingest_running = function() return true end,
		defer_flush_buffer = function() return true end,
		flush_buffer = function() end,
		stop = function() return true end,
		log_shortcut = function(value) shortcuts[#shortcuts + 1] = value end,
		log_clipboard_event = function(kind, app, meta)
			clipboard[#clipboard + 1] = { kind = kind, app = app, meta = meta }
			return true
		end,
	}
	package.loaded["metrics.engine.journal.log_manager"] = log_manager
	package.loaded["metrics.engine.context_tracker"] = {
		init = function(state) context_state = state; return true end,
		update_private_status = function() end,
		app_watcher_cb = function() end,
		capture_frontmost_app = function()
			context_state.is_secure_field = false
			return true
		end,
	}
	package.loaded["metrics.adapters.kc_bridge"] = {
		init = function() return true end,
		set_log_manager = function() end,
		start = function() return true end,
		stop = function() return true end,
	}
	package.loaded["metrics.engine.system.watchers"] = {
		init = function() return true end,
		caffeinate_cb = function() end,
		init_hardware_watchers = function() return true end,
		stop_hardware_watchers = function() return true end,
		check_idle = function() end,
		perform_maintenance = function() end,
	}
	package.loaded["core.process.adapters.lifecycle"] = {
		onAppActivate = function() end,
		start = function() return true end,
		stop = function() return true end,
	}
	package.loaded["platform.input.keyboard_hook"] = {
		start = function(options)
			if options then captured_handle = options.onEvent end
			return true
		end,
		stop = function() return true end,
		isRunning = function() return true end,
	}
	package.loaded["layouts.adapters.input_source_broker"] = {
		subscribe = function() return true end,
		unsubscribe = function() return true end,
	}
	package.loaded["hotstrings.engine.expander"] = { get_shift_side = function() return nil end }
	package.loaded["menu.engine.manifest_reader"] = { default_for = function(path) return path:find("_minutes", 1, true) and 0 or true end }
	package.loaded["settings.engine.paths"] = { get_config_dir = function() return "/tmp" end, metrics_dir = function() return "/tmp/metrics" end,
		metrics_cache_dir = function() return "/tmp/metrics_cache" end }

	package.loaded["tests.stubs.hs"] = nil
	local base = require("tests.stubs.hs")
	local keycodes = {}
	for key, value in pairs(base.keycodes) do keycodes[key] = value end
	keycodes.map = base.keycodes.map
	keycodes.currentLayout = function() return "ABC" end
	keycodes.inputSourceChanged = function() end
	local application = {
		watcher = base.application.watcher,
		frontmostApplication = function()
			return {
				title = function() return "TestApp" end,
				name = function() return "TestApp" end,
				bundleID = function() return "com.example.Test" end,
				mainWindow = function() return nil end,
			}
		end,
	}
	local caffeinate = {
		watcher = {
			new = function()
				return {
					start = function(self) return self end,
					stop = function(self) return self end,
				}
			end,
		},
	}

	package.loaded["metrics.engine.init"] = nil
	local keystats = helpers.load_with_stubs("metrics.engine.init", {
		keycodes = keycodes,
		application = application,
		caffeinate = caffeinate,
	})
	local live_hs = require("hs")
	local prior_timer_count = #live_hs.timer.__timers
	helpers.assert_eq(keystats.start({ is_paused = function() return paused.value end }), true,
		"the provenance fixture must start before it drives the real callback")
	local settled = 0
	for index = prior_timer_count + 1, #live_hs.timer.__timers do
		local timer = live_hs.timer.__timers[index]
		if timer.delay == 0 and timer.running then
			timer:fire()
			settled = settled + 1
		end
	end
	helpers.assert_eq(settled, 1,
		"exactly the deferred foreground-context capture must settle before input")
	helpers.assert_not_nil(captured_handle, "KeyboardHook must receive the real handle_key callback")
	return {
		keystats = keystats,
		context_state = context_state,
		handle = captured_handle,
		shortcuts = shortcuts,
		clipboard = clipboard,
		paused = paused,
		synthetic = require("platform.input.synthetic_input"),
		provenance = require("diagnostics.adapters.event_provenance"),
		hs = require("hs"),
		cleanup = function()
			for _, name in ipairs({
				"metrics.engine.init",
				"metrics.engine.journal.log_manager",
				"metrics.adapters.clipboard_telemetry",
				"metrics.engine.context_tracker",
				"metrics.adapters.kc_bridge",
				"metrics.engine.system.watchers",
				"core.process.adapters.lifecycle",
				"platform.input.keyboard_hook",
				"diagnostics.adapters.event_provenance",
				"platform.input.synthetic_input",
				"hotstrings.engine.expander",
				"menu.engine.manifest_reader",
				"settings.engine.paths",
			}) do
				package.loaded[name] = nil
			end
		end,
	}
end


--- Adds the native getters keystats needs to an adapter-created Cmd+V event.
--- @param fixture table
--- @param event table
--- @return table event
local function decorate_paste_event(fixture, event)
	event.getType = function() return fixture.hs.eventtap.event.types.keyDown end
	event.getKeyCode = function() return KEYCODE_V end
	event.getFlags = function() return { cmd = true } end
	event.getCharacters = function() return "v" end
	return event
end


--- Creates an untagged physical Cmd+V.
--- @param fixture table
--- @return table event
local function physical_paste_event(fixture)
	local properties = fixture.hs.eventtap.event.properties
	return {
		getType = function() return fixture.hs.eventtap.event.types.keyDown end,
		getKeyCode = function() return KEYCODE_V end,
		getFlags = function() return { cmd = true } end,
		getCharacters = function() return "v" end,
		getProperty = function(_self, property)
			if property == properties.eventSourceUserData then return 0 end
			return fixture.hs.processInfo.processID
		end,
	}
end


--- Creates an untagged physical Cmd+C.
--- @param fixture table
--- @return table event
local function physical_copy_event(fixture)
	local event = physical_paste_event(fixture)
	event.getKeyCode = function() return 8 end
	event.getCharacters = function() return "c" end
	return event
end


--- Creates a real tagged replacement Cmd+V keyDown.
--- @param fixture table
--- @return table event
local function owned_paste_event(fixture)
	local tx = fixture.synthetic.begin("test.paste", "replacement")
	local batch = fixture.synthetic.begin_callback(tx)
	fixture.synthetic.keyStroke(batch, { "cmd" }, "v")
	local _, events = fixture.synthetic.finish_callback(batch, true)
	fixture.synthetic.seal(tx)
	return decorate_paste_event(fixture, events[1])
end


helpers.describe("keystats: tagged paste is never persisted as a shortcut", function()
	helpers.it("keeps the physical Cmd+V shortcut path live", function()
		local fixture = load_fixture()
		helpers.assert_eq(fixture.context_state.is_secure_field, false,
			"the negative control requires a committed non-secure foreground context")
		helpers.assert_eq(fixture.keystats.may_persist(), true,
			"the negative control must reach an enabled, unpaused persistence sink")
		fixture.handle(physical_paste_event(fixture))
		helpers.assert_eq(#fixture.shortcuts, 1,
			"the negative control must reach real shortcut persistence")
		helpers.assert_eq(fixture.shortcuts[1], "Cmd+V")
		fixture.cleanup()
	end)

	helpers.it("filters a real tag after another eventtap consumer claimed it", function()
		local fixture = load_fixture()
		local event = owned_paste_event(fixture)
		local first_consumer = fixture.provenance.classify(event, "keymap")
		helpers.assert_true(first_consumer and first_consumer.owned)
		fixture.handle(event)
		helpers.assert_eq(#fixture.shortcuts, 0,
			"consumer ordering must not turn an owned paste into a human shortcut")
		local keystats_claim = fixture.provenance.classify(event, "keystats")
		helpers.assert_true(keystats_claim and keystats_claim.duplicate,
			"the real keystats callback must have claimed its independent slot")
		fixture.cleanup()
	end)
end)

helpers.describe("keystats: physical copy and paste chords feed events_clipboard", function()
	helpers.it("macos-clipboard-rows: Cmd+C, five Cmd+V and their burst are clipboard rows", function()
		local fixture = load_fixture()
		fixture.handle(physical_copy_event(fixture))
		for _ = 1, 5 do fixture.handle(physical_paste_event(fixture)) end
		local kinds = {}
		for _, row in ipairs(fixture.clipboard) do kinds[#kinds + 1] = row.kind end
		helpers.assert_eq(kinds, { "clipboard_copy", "clipboard_paste", "clipboard_paste", "clipboard_paste",
			"clipboard_paste", "clipboard_paste", "paste_burst" })
		helpers.assert_eq(fixture.clipboard[1].meta, { content_type = "unknown" })
		helpers.assert_eq(fixture.clipboard[2].meta.source_app, fixture.clipboard[1].app,
			"a paste names the application of the copy it follows")
		helpers.assert_true(fixture.clipboard[2].meta.copy_lag_ms >= 0)
		helpers.assert_eq(fixture.clipboard[7].meta.count, 5)
		fixture.cleanup()
	end)

	helpers.it("macos-clipboard-provenance: a tagged paste is no row, a paused copy clears the provenance", function()
		local fixture = load_fixture()
		fixture.handle(owned_paste_event(fixture))
		helpers.assert_eq(#fixture.clipboard, 0, "the driver's own Cmd+V is not the user's paste")
		fixture.handle(physical_copy_event(fixture))
		fixture.paused.value = true
		fixture.handle(physical_copy_event(fixture))
		fixture.handle(physical_paste_event(fixture))
		helpers.assert_eq(#fixture.clipboard, 1, "a paused copy or paste is no row")
		fixture.paused.value = false
		fixture.handle(physical_paste_event(fixture))
		helpers.assert_eq(fixture.clipboard[2].kind, "clipboard_paste")
		helpers.assert_eq(fixture.clipboard[2].meta, { copy_lag_ms = -1, source_app = "" },
			"the paused copy cleared the provenance of the recorded one")
		fixture.cleanup()
	end)
end)
