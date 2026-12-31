--- tests/unit/gestures/engine/actions/test_fixture_scope.lua

--- ==============================================================================
--- MODULE: Gesture Actions Fixture Isolation
--- DESCRIPTION:
--- Verifies exact cache restoration and native rebinding across fixture outcomes.
--- ==============================================================================

local helpers = require("tests.helpers")
-- Stateless modules every owner now reads (generated constants, the window opener); loaded
-- before any snapshot so they are not mistaken for residue of the fixture under test.
require("settings._generated.keys")
require("keyboard.adapters.event_tap_gate")
require("core.ui.engine.window_opener")
require("shortcuts.engine.actions.own_features")
local Fixture = require("tests.support.gestures.actions_fixture")

local function snapshot()
	local saved = {}
	for name, value in pairs(package.loaded) do saved[name] = value end
	return saved
end

local function with_observer(callback)
	local saved, native = snapshot(), rawget(_G, "hs")
	local loader = helpers.load_with_stubs
	local outcome = table.pack(xpcall(callback, debug.traceback))
	helpers.load_with_stubs = loader
	for name in pairs(package.loaded) do
		if saved[name] == nil then package.loaded[name] = nil end
	end
	for name, value in pairs(saved) do package.loaded[name] = value end
	_G.hs = native
	if not outcome[1] then error(outcome[2], 0) end
end

helpers.describe("Gesture actions fixture ownership", function()
	for _, initial in ipairs({ "absent", "false", "existing" }) do
		for _, mode in ipairs({ "success", "callback failure", "construction failure" }) do
			helpers.it("(gesture-fixture-scope) restores " .. initial .. " owners after " .. mode, function()
				with_observer(function()
					local sentinel
					if initial == "false" then sentinel = false end
					if initial == "existing" then sentinel = {} end
					for _, name in ipairs({ "gestures.engine.actions", "core.ui.engine.notifications",
						"core.events.timer_scheduler", "_generated.gesture_emit_actions",
						"_generated.action_catalogue", "settings.engine.publication.binding_identity", "tap_hold.engine.key_combinations", "settings.engine.publication.binding_publication", "settings.engine.publication.keyboard_publication", "core.text._generated.identifiers", "hs", "hs.timer",
						"ai.engine.prediction.translate", "menu.engine.manifest_reader_core", "core.timing.engine.timings_core", "core.text.engine.toml_codec.record_scanner", "ui.menu.gesture_fixture_unrelated" }) do
						package.loaded[name] = sentinel
					end
					_G.hs = sentinel
					local expected = snapshot()
					local marker = "injected gesture fixture failure"
					local loader = helpers.load_with_stubs
					local constructions = 0
					helpers.load_with_stubs = function(...)
						local result = loader(...)
						local scanner = package.loaded["core.text.engine.toml_codec.record_scanner"]
						helpers.assert_type(scanner, "table", "construction loads the real reader's scanner child")
						helpers.assert_type(scanner.advance, "function")
						local header = '[["owned#literal"]] # outside'
						local depth, quote, comment = scanner.advance(header, 0, nil)
						helpers.assert_eq(depth, 0)
						helpers.assert_nil(quote)
						helpers.assert_eq(comment, header:find("# outside", 1, true))
						local translation = package.loaded["ai.engine.prediction.translate"]
						helpers.assert_type(translation, "table", "construction loads the real transitive translation owner")
						helpers.assert_type(translation.is_language_text, "function")
						helpers.assert_eq(translation.is_language_text("English"), true)
						helpers.assert_eq(translation.is_language_text(" "), false)
						local identity = package.loaded["settings.engine.publication.binding_identity"]
						local publication = package.loaded["settings.engine.publication.binding_publication"]
						helpers.assert_type(publication, "table", "construction loads the real accessor authority")
						helpers.assert_type(publication.owner_is_current, "function")
						helpers.assert_type(identity, "table", "construction loads the real shared admission owner")
						helpers.assert_type(identity.gesture_binding_fits, "function")
						local pair_policy = package.loaded["tap_hold.engine.key_combinations"]
						helpers.assert_type(pair_policy, "table", "construction loads the real ordered-pair dependency")
						helpers.assert_nil(getmetatable(pair_policy), "the actual shared pair policy is a plain module")
						helpers.assert_eq(pair_policy.PAIR_SEPARATOR, "_then_")
						helpers.assert_type(pair_policy.pair, "function")
						helpers.assert_eq(pair_policy.pair("space", "tab"), "space_then_tab")
						local keyboard = package.loaded["settings.engine.publication.keyboard_publication"]
						helpers.assert_type(keyboard, "table", "construction loads the real keyboard publication owner")
						helpers.assert_type(keyboard.publish, "function")
						helpers.assert_type(keyboard.current, "function")
						helpers.assert_nil(keyboard.current(nil), "an absent native owner cannot publish a catalogue")
						local catalogue = { prefix = "", slots = { tap_3 = true } }
						helpers.assert_eq(identity.gesture_binding_fits("tap_3", catalogue), true)
						helpers.assert_eq(identity.gesture_binding_fits("removed_slot", catalogue), false)
						helpers.assert_nil(identity.gesture_binding_fits("keyboard__primary_1", catalogue))
						constructions = constructions + 1
						if mode == "construction failure" then error(marker, 0) end
						return result
					end
					local outcome = table.pack(pcall(Fixture.with_fixture, function(fresh, with_features)
						local actions, calls = fresh()
						helpers.assert_type(actions.execute_single, "function")
						with_features(actions, calls, function(shortcuts, gestures)
							helpers.assert_type(shortcuts, "table")
							helpers.assert_type(gestures, "table")
						end)
						if mode == "callback failure" then error(marker, 0) end
						return "completed", nil, false
					end))
					helpers.load_with_stubs = loader
					helpers.assert_eq(constructions, 1, "failure follows real native construction")
					helpers.assert_eq(outcome[1], mode == "success")
					if mode == "success" then
						helpers.assert_eq(outcome.n, 4)
						helpers.assert_eq(outcome[2], "completed")
						helpers.assert_nil(outcome[3])
						helpers.assert_eq(outcome[4], false)
					else
						helpers.assert_true(tostring(outcome[2]):find(marker, 1, true) ~= nil)
					end
					helpers.assert_true(rawequal(rawget(_G, "hs"), sentinel), "restore native identity")
					for name, value in pairs(expected) do
						helpers.assert_true(rawequal(package.loaded[name], value), "restore cache identity: " .. name)
					end
					for name in pairs(package.loaded) do
						helpers.assert_true(expected[name] ~= nil, "no new cache residue: " .. name)
					end
				end)
			end)
		end
	end

	helpers.it("(gesture-fixture-scope) rebinds real consumers on every construction", function()
		with_observer(function()
			Fixture.with_fixture(function(fresh)
				local previous_timer, previous_notifications
				for attempt = 1, 2 do
					local _, calls = fresh()
					local timer = require("core.events.timer_scheduler")
					local notifications = require("core.ui.engine.notifications")
					local clock_reads, notification_creations = 0, 0
					calls.hs.timer.secondsSinceEpoch = function()
						clock_reads = clock_reads + 1
						return attempt * 101
					end
					calls.hs.notify.new = function()
						notification_creations = notification_creations + 1
						return nil
					end
					helpers.assert_eq(timer.now(), attempt * 101)
					helpers.assert_eq(clock_reads, 1)
					helpers.assert_eq(notifications.notify("fixture probe"), false)
					helpers.assert_eq(notification_creations, 1)
					if attempt == 2 then
						helpers.assert_true(timer ~= previous_timer)
						helpers.assert_true(notifications ~= previous_notifications)
					end
					previous_timer, previous_notifications = timer, notifications
				end
			end)
		end)
	end)

	helpers.it("(gesture-fixture-scope) rejects escaped constructors after scope closure", function()
		with_observer(function()
			local fresh, with_features = Fixture.with_fixture(function(load, feature) return load, feature end)
			for _, callback in ipairs({ fresh, with_features }) do
				local ok, reason = pcall(callback)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(reason):find("no longer active", 1, true) ~= nil)
			end
		end)
	end)
end)
