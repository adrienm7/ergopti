--- tests/unit/gestures/engine/actions/test_terminal_chords.lua

--- ==============================================================================
--- MODULE: Terminal Chords
--- DESCRIPTION:
--- Copy, Cut and Paste by the focused application (terminal-copy-never-interrupts):
--- a terminal gets its own keys, never Ctrl+C, and every other application the
--- ordinary ones, whatever asked for the action.
--- ==============================================================================

local helpers = require("tests.helpers")
local Emitter = require("gestures.engine.combo_emitter")
local WordReset = require("hotstrings.engine.word_reset")
local Rows = require("_generated.gesture_emit_actions")
local Chords = require("_generated.terminal_chords")
local TerminalChords = require("gestures.engine.terminal_chords")

--- Runs body(run) over the real action manager; run(action, app_id) returns the
--- combinations the virtual keyboard was given and what the action answered.
local function with_manager(body)
	local saved, chords = package.loaded["gestures.engine.combo_emitter"], package.loaded["gestures.engine.terminal_chords"]
	local pressed, app = {}, nil
	package.loaded["gestures.engine.combo_emitter"] = {
		press = function(combo) pressed[#pressed + 1] = combo; return true end,
		can_fallback = function() return false end,
	}
	local ok, err = pcall(function()
		local manager = helpers.load_module("gestures.engine.manager")
		helpers.load_module("gestures.engine.terminal_chords").watch(function() return app end, WordReset.is_terminal_app)
		body(function(action, app_id)
			app, pressed = app_id, {}
			local answer = manager.execute_action(action, "tap_hold")
			return table.concat(pressed, " "), answer
		end)
	end)
	package.loaded["gestures.engine.combo_emitter"], package.loaded["gestures.engine.terminal_chords"] = saved, chords
	if not ok then error(err, 0) end
end

helpers.describe("Copy, Cut and Paste in a terminal (terminal-copy-never-interrupts)", function()
	helpers.it("each application gets its own keys", function()
		with_manager(function(run)
			for app, expected in pairs({
				["firefox"] = { "ctrl+c", "ctrl+x", "ctrl+v" },
				["org.gnome.Terminal"] = { "ctrl+Insert", "ctrl+Insert", "ctrl+shift+v" },
				["org.kde.konsole"] = { "ctrl+Insert", "ctrl+Insert", "ctrl+shift+v" },
				["Alacritty"] = { "ctrl+shift+c", "ctrl+shift+c", "ctrl+shift+v" },
				["URxvt"] = { "ctrl+alt+c", "ctrl+alt+c", "ctrl+alt+v" },
				["com.mitchellh.ghostty"] = { "ctrl+shift+c", "ctrl+shift+c", "ctrl+shift+v" },
			}) do
				helpers.assert_eq({ (run("copy", app)), (run("cut", app)), (run("paste", app)) }, expected, app)
			end
			helpers.assert_eq((run("select_all", "org.gnome.Terminal")), Rows.select_all, "another action is left alone")
		end)
	end)

	helpers.it("a terminal with no copy key is sent nothing, and the action says so", function()
		with_manager(function(run)
			local sent, answer = run("copy", "XTerm")
			helpers.assert_eq(sent, "")
			helpers.assert_eq(answer, false)
		end)
	end)

	helpers.it("an application nobody named gets the copy no terminal takes for an interrupt", function()
		with_manager(function(run)
			helpers.assert_eq((run("copy", nil)), "ctrl+Insert")
			helpers.assert_eq((run("paste", nil)), "ctrl+v")
		end)
	end)

	helpers.it("names only terminals the driver knows, with keys it can press", function()
		for app, chords in pairs(Chords.apps) do
			helpers.assert_true(WordReset.is_terminal_app(app), app .. " is no terminal for word_reset.lua")
			for _, chord in pairs(chords) do
				helpers.assert_true(chord == "" or Emitter.parse(chord) ~= nil, app .. ": " .. chord)
				helpers.assert_true(chord ~= "ctrl+c", app)
			end
		end
	end)

	helpers.it("the daemon resolves every action's chord by the focused application", function()
		local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
		local source = file:read("*a")
		file:close()
		helpers.assert_contains(source, 'require("gestures.engine.terminal_chords").watch(function() return _cached_app_id end, WordReset.is_terminal_app)')
		helpers.assert_contains(source, "copies_once = function() return WordReset.is_terminal_app(_cached_app_id) end")
	end)

	helpers.it("a tap's copy is sent once to a terminal, unchecked, and checked elsewhere", function()
		local TAP = '[tap_hold]\nenabled = true\ninherit_defaults = false\n[tap_hold.keys.caps_lock]\ntap_action = "copy"\n'
		for _, terminal in ipairs({ true, false }) do
			local reads = 0
			require("tests.support.core.input_owner_fixture").with_manager_session({
				tap_hold_text = TAP, nav_fixture = true, copies_once = function() return terminal end,
				clipboard = { change_counter = function() reads = reads + 1; return 1 end },
			}, function(session)
				session.edge("a", 58, 1, 0)
				session.edge("a", 58, 0, 50)
				helpers.assert_eq(#session.actions, 1)
				helpers.assert_eq(reads, terminal and 0 or 1, "the counter a second send would be judged by")
			end)
		end
	end)
end)
