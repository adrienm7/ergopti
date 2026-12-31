--- tests/unit/shortcuts/engine/lifecycle/test_facade_start_stop.lua

--- ==============================================================================
--- MODULE: Shortcuts Facade Start and Stop
--- DESCRIPTION:
--- What the Shortcuts facade does when the feature starts and stops: the order
--- its children are taken and released in, what a refusal undoes, what a pause
--- or a second start arriving in the middle does, and what it hands to the
--- children it wires together.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.lifecycle.facade_desk")

local FULL_START = "actions.resume_after_cleanup,bindings.release_pause_admission,bindings.start,"
	.. "keyboard.release_pause_admission,keyboard.start,wheel.start,sequences.stop,sequences.start"
local FULL_STOP = "actions.force_cleanup,bindings.stop,script.stop,keyboard.stop,wheel.stop,sequences.stop"

helpers.describe("Shortcuts facade: what it publishes", function()
	helpers.it("answers with its children's own functions and values", function()
		Desk.with_facade(nil, function(facade, desk)
			local c = desk.children
			local expected = {
				bindings = { list_shortcuts = "list_shortcuts", enable = "enable", disable = "disable",
					is_enabled = "is_enabled", is_bound = "is_bound", set_wrap_pairs_getter = "set_wrap_pairs_getter",
					set_chatgpt_url = "set_chatgpt_url", get_chatgpt_url = "get_chatgpt_url",
					DEFAULT_CHATGPT_URL = "DEFAULT_CHATGPT_URL" },
				wheel = { pause_layer_wheel = "pause", resume_layer_wheel = "resume", is_layer_wheel_bound = "is_bound" },
				script = { ACTIONS = "ACTIONS", ACTION_LABELS = "ACTION_LABELS", PAUSE_OWNER_IDS = "PAUSE_OWNER_IDS",
					SCRIPT_BINDING_PREFIX = "BINDING_PREFIX", start_script_control = "start",
					stop_script_control = "stop", is_paused = "is_paused",
					is_pause_transition_pending = "is_pause_transition_pending", get_pause_epoch = "get_pause_epoch",
					register_pause_owner = "register_pause_owner", set_shortcut_action = "set_shortcut_action",
					get_shortcut_actions = "get_shortcut_actions", set_script_chords_enabled = "set_chords_enabled",
					script_chords_enabled = "chords_enabled", script_chord_slots = "slots",
					script_chord_runs = "slot_runs", script_chord_hint_slot = "hint_slot",
					script_chord_holder = "chord_holder", karabiner_script_chords = "karabiner_chords",
					set_on_pause_change = "set_on_pause_change", set_extras = "set_extras",
					toggle_script_control = "toggle" },
				keyboard = { start_keyboard_shortcuts = "start", stop_keyboard_shortcuts = "stop",
					set_keyboard_action = "set_action", get_keyboard_action = "get_action",
					get_keyboard_slot_label = "get_slot_label", get_keyboard_slot_chord = "get_slot_chord",
					get_keyboard_assignments = "get_assignments",
					get_keyboard_group_label = "get_keyboard_group_label",
					get_keyboard_group_modifiers_label = "get_keyboard_group_modifiers_label",
					available_keyboard_slots = "available_slots", assigned_keyboard_slots = "assigned_slots",
					keyboard_binding_id = "binding_id", configure_star_slot = "configure_star_slot" },
			}
			for owner, names in pairs(expected) do
				for published, source in pairs(names) do
					helpers.assert_not_nil(c[owner][source], owner .. "." .. source)
					helpers.assert_true(rawequal(facade[published], c[owner][source]), published)
				end
			end
			helpers.assert_true(rawequal(facade.get_keyboard_slot_groups(), c.keyboard.SLOT_GROUPS))
		end)
	end)

	helpers.it("starts from the shipped defaults", function()
		Desk.with_facade(nil, function(facade, desk)
			local Manifest = require("menu.engine.manifest_reader")
			local chords, chords_on = require("keyboard.engine.layers.script_chord_catalogue").defaults()
			local state = facade.DEFAULT_STATE
			helpers.assert_eq(state.shortcuts,
				Manifest.default_for(require("settings._generated.keys").KEY.SHORTCUTS_ENABLED))
			helpers.assert_eq(state.script_control_enabled, chords_on)
			helpers.assert_eq(state.script_control_shortcuts, chords)
			helpers.assert_eq(state.chatgpt_url, "https://example.invalid/")
			helpers.assert_true(rawequal(desk.timed_pause_installed_on, desk.children.script),
				"the timed pause is installed on script control")
		end)
	end)

	helpers.it("lets registrar hotkeys deliver only while the script is not paused", function()
		Desk.with_facade(nil, function(_, desk)
			helpers.assert_eq(desk.guard(), true)
			desk.script_paused = true
			helpers.assert_eq(desk.guard(), false)
		end)
	end)
end)

helpers.describe("Shortcuts facade: start", function()
	helpers.it("takes every child in order and commits", function()
		Desk.with_facade(nil, function(facade, desk)
			helpers.assert_eq(facade.start(), true)
			helpers.assert_eq(Desk.take(desk), FULL_START)
			helpers.assert_eq(desk.args["actions.resume_after_cleanup"][1], "shortcut_bindings")
		end)
	end)

	helpers.it("starts children that have no pause admission to release", function()
		Desk.with_facade({ without = { "bindings.release_pause_admission", "keyboard.release_pause_admission" } },
			function(facade, desk)
				helpers.assert_eq(facade.start(), true)
				helpers.assert_true(Desk.take(desk):find("bindings.start,keyboard.start", 1, true) ~= nil)
			end)
	end)

	helpers.it("does not start a child whose admission stays closed", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.answers["bindings.release_pause_admission"] = false
			helpers.assert_eq(facade.start(), false)
			helpers.assert_eq(Desk.take(desk), "actions.resume_after_cleanup,bindings.release_pause_admission,"
				.. "bindings.stop,actions.force_cleanup")
		end)
	end)

	helpers.it("undoes the children it took when the layer wheel cannot be released", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.answers["wheel.start"] = false
			helpers.assert_eq(facade.start(), false)
			helpers.assert_true(Desk.take(desk):find(
				"wheel.start,wheel.stop,keyboard.stop,bindings.stop,actions.force_cleanup", 1, true) ~= nil)
		end)
	end)

	for _, during in ipairs({ "bindings.release_pause_admission", "bindings.start" }) do
		helpers.it("gives up when a pause arrives during " .. during, function()
			Desk.with_facade(nil, function(facade, desk)
				desk.hooks[during] = function() facade.pause_bindings("script") end
				helpers.assert_eq(facade.start(), false)
				local calls = Desk.take(desk)
				helpers.assert_nil(calls:find("keyboard.start", 1, true), calls)
				if during == "bindings.release_pause_admission" then
					helpers.assert_nil(calls:find("bindings.start", 1, true), calls)
				end
			end)
		end)

		helpers.it("gives up when a pause comes and goes during " .. during, function()
			Desk.with_facade(nil, function(facade, desk)
				desk.hooks[during] = function()
					facade.pause_bindings("script")
					facade.release_bindings_pause_claim("script")
				end
				helpers.assert_eq(facade.start(), false, "the claim is gone, the transaction is still stale")
				helpers.assert_nil(Desk.take(desk):find("keyboard.start", 1, true))
			end)
		end)
	end

end)

helpers.describe("Shortcuts facade: a start overtaken", function()
	helpers.it("gives up when the layer is stopped during a child's start", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.hooks["keyboard.start"] = function() facade.stop() end
			helpers.assert_eq(facade.start(), false)
			helpers.assert_nil(Desk.take(desk):find("wheel.start", 1, true))
		end)
	end)

	helpers.it("refuses a second start arriving inside the first one", function()
		Desk.with_facade(nil, function(facade, desk)
			local nested
			desk.hooks["bindings.start"] = function()
				desk.hooks["bindings.start"] = nil
				nested = facade.start()
			end
			helpers.assert_eq(facade.start(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(Desk.take(desk), FULL_START)
			helpers.assert_eq(facade.start(), true, "the finished transaction no longer blocks")
		end)
	end)

	helpers.it("refuses to start while a claim holds the layer", function()
		Desk.with_facade(nil, function(facade, desk)
			facade.pause_bindings("script")
			Desk.take(desk)
			helpers.assert_eq(facade.start(), false)
			helpers.assert_eq(Desk.take(desk), "")
		end)
	end)

	helpers.it("undoes a transaction that claims success after losing its admission", function()
		Desk.with_facade(nil, function(facade, desk)
			-- A transaction that ignores the refused step is what the final
			-- boundary check protects against.
			require("core.lifecycle.engine.startup_transaction").run = function()
				facade.pause_bindings("script")
				desk.calls = {}
				desk.answers["keyboard.stop"] = false
				desk.answers["wheel.stop"] = "raise"
				return true
			end
			helpers.assert_eq(facade.start(), false)
			helpers.assert_eq(Desk.take(desk),
				"sequences.stop,wheel.stop,keyboard.stop,bindings.stop,actions.force_cleanup")
			helpers.assert_true(Desk.logged(desk, "rollback for 'keyboard_shortcuts' did not settle: false"))
			helpers.assert_true(Desk.logged(desk, "rollback for 'layer_wheel' did not settle"))
			helpers.assert_true(Desk.logged(desk, "RAISED:wheel.stop"))
			helpers.assert_eq(Desk.logged(desk, "rollback for 'bindings'"), false)
		end)
	end)
end)

helpers.describe("Shortcuts facade: sequences", function()
	helpers.it("wires the sequences to the actions, the keys, the notices and the front app", function()
		Desk.with_facade(nil, function(facade, desk)
			local sent = {}
			local saved = {}
			local doubles = {
				["platform.input.text_sender"] = { pressKey = function(key, mods) sent[#sent + 1] = key .. mods; return "pressed" end },
				["core.ui.engine.notifications"] = { notify = function(t, m) return t .. ":" .. m end },
				["platform.focus.running_application"] = { frontmost = function() return sent.front end },
			}
			for name, double in pairs(doubles) do saved[name], package.loaded[name] = package.loaded[name], double end
			local ok, detail = pcall(function()
				helpers.assert_eq(facade.start(), true)
				local ports = desk.args["sequences.start"][1]
				helpers.assert_eq(ports.execute("copy", "slot"), "copy@slot")
				helpers.assert_eq(ports.press("a", "cmd"), "pressed")
				helpers.assert_eq(ports.notify("Title", "Body"), "Title:Body")
				helpers.assert_nil(ports.app(), "no front application, no bundle")
				sent.front = { bundleID = function() return "com.example.editor" end }
				helpers.assert_eq(ports.app(), "com.example.editor")
				helpers.assert_eq(ports.active(), false)
				desk.bindings_started = true
				helpers.assert_eq(ports.active(), true)
				helpers.assert_eq(ports.action_label("copy"), "label of copy")
			end)
			for name in pairs(doubles) do package.loaded[name] = saved[name] end
			if not ok then error(detail, 0) end
		end)
	end)

	helpers.it("keeps the other shortcuts when the sequences cannot be read, and says so", function()
		Desk.with_facade(nil, function(facade, desk)
			desk.answers["sequences.start"] = "raise"
			helpers.assert_eq(facade.start(), true)
			helpers.assert_true(Desk.logged(desk, "Shortcut sequences not started"))
			helpers.assert_true(Desk.logged(desk, "RAISED:sequences.start"))
		end)
	end)
end)

helpers.describe("Shortcuts facade: stop", function()
	helpers.it("releases every child, script control included", function()
		Desk.with_facade(nil, function(facade, desk)
			helpers.assert_eq(facade.stop(), true)
			helpers.assert_eq(Desk.take(desk), FULL_STOP)
			helpers.assert_eq(facade.stop_sequences(), true)
			helpers.assert_eq(#desk.errors, 0)
		end)
	end)

	for _, answer in ipairs({ false, "nil", "raise" }) do
		helpers.it("asks every child and names the one answering " .. tostring(answer), function()
			Desk.with_facade(nil, function(facade, desk)
				desk.answers["bindings.stop"] = answer
				helpers.assert_eq(facade.stop(), false)
				helpers.assert_eq(Desk.take(desk), FULL_STOP)
				helpers.assert_true(Desk.logged(desk, "shortcuts: Shortcut child 'bindings' stop did not settle"))
			end)
		end)
	end
end)

return true
