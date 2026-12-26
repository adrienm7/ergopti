--- tests/unit/hotstrings/engine/engine/test_word_reset_engine_calls.lua

--- ==============================================================================
--- MODULE: Word Reset Engine Calls — Unit Tests (Linux)
--- DESCRIPTION:
--- Exactly what the hotstring engine is told for each control key, emitted
--- arrow, tap-hold command and submitted terminal line (word start, line start,
--- AI effect, AI context), and the recognition helpers behind those choices.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.word_reset_settings_world")

local EDITOR, BROWSER = "org.gnome.TextEditor", "firefox"

--- Runs `body` with the named switches off (every other one at its default).
--- @param off table Array of switch names.
--- @param body function body(subject, engine, calls)
local function with_switches(off, body)
	World.run(nil, nil, function(subject)
		local section = {}
		for _, name in ipairs(off) do section[name] = false end
		helpers.assert_true(subject.adopt_configuration({ hotstrings = section }))
		body(subject, World.engine())
	end)
end

--- A case runner: one control event, its returned effect and the engine calls.
--- @param case table { key, detail, app, effect, calls }.
local function check_control(case, off)
	with_switches(off or {}, function(subject, engine, calls)
		helpers.assert_eq(subject.apply_control(engine, case.key, case.detail, case.app), case.effect)
		helpers.assert_eq(calls, case.calls)
	end)
end

local function chord(key, ...)
	local mods = {}
	for _, name in ipairs({ ... }) do mods[name] = true end
	return { key = key, mods = mods }
end

local function shortcut(detail, app, at_line_start)
	return { key = "shortcut", detail = detail, app = app or EDITOR, effect = "word_start",
		calls = { "reset(true," .. tostring(at_line_start == true) .. ",navigation,nil)" } }
end

local CONTROLS = {
	["an arrow"] = { key = "left", effect = "word_start", calls = { "reset(true,false,navigation,nil)" } },
	["Escape"] = { key = "escape", effect = "word_start", calls = { "reset(true,false,navigation,nil)" } },
	["Home"] = { key = "home", effect = "unknown", calls = { "reset(false,false,navigation,nil)" } },
	["Alt+Backspace"] = { key = "backspace", detail = chord("backspace", "alt"), effect = "unknown",
		calls = { "reset(false,false,nil,gone)" } },
	["Ctrl+Backspace"] = { key = "backspace", detail = chord("backspace", "ctrl"), effect = "word_start",
		calls = { "reset(true,nil,nil,word_deleted)" } },
	["a shortcut without detail"] = shortcut(nil),
	["a shortcut without a key"] = shortcut({ mods = { ctrl = true } }),
	["Ctrl+A"] = shortcut(chord("a", "ctrl"), EDITOR, true),
	["Ctrl+L in a browser"] = shortcut(chord("L", "ctrl"), BROWSER, true),
	["Alt+A"] = shortcut(chord("a", "alt"), EDITOR),
	["Super+L in a browser"] = shortcut(chord("l", "meta"), BROWSER),
}

helpers.describe("word reset engine calls: control keys", function()
	for name, case in pairs(CONTROLS) do
		helpers.it("word reset engine calls, tells the engine what " .. name .. " did", function()
			check_control(case)
		end)
	end

	helpers.it("word reset engine calls, keeps the word but reports the caret move when an option is off", function()
		check_control({ key = "left", effect = "kept", calls = { "forget_hand_typed()", "navigated()" } },
			{ "arrow_resets_word" })
	end)

	helpers.it("word reset engine calls, submits a terminal line on a bare Enter only", function()
		with_switches({}, function(subject, engine, calls)
			helpers.assert_true(subject.apply_typed_newline(engine, "\n", "kitty"))
			helpers.assert_eq(calls, { "reset(true,true,navigation,elsewhere)" })
			helpers.assert_eq(subject.apply_typed_newline(engine, "a", "kitty"), false)
			helpers.assert_eq(subject.apply_typed_newline(engine, "\n", EDITOR), false)
			helpers.assert_eq(#calls, 1)
		end)
	end)

	helpers.it("word reset engine calls, gives each modifier alone to the shortcut owner", function()
		with_switches({}, function(subject)
			for _, mod in ipairs({ "ctrl", "alt", "meta" }) do
				helpers.assert_eq(subject.control_owner("f5", { mods = { [mod] = true } }), "shortcut", mod)
			end
			helpers.assert_eq(subject.control_owner("f5", { mods = { shift = true } }), nil)
			helpers.assert_eq(subject.control_owner("shortcut", nil), "shortcut")
		end)
	end)
end)

helpers.describe("word reset engine calls: emitted arrows and tap-hold commands", function()
	helpers.it("word reset engine calls, applies an emitted arrow under its option", function()
		with_switches({}, function(subject, engine, calls)
			helpers.assert_eq(subject.apply_emitted_combo(engine, "ctrl+Right"), "word_start")
			helpers.assert_eq(calls, { "reset(true,nil,navigation)" })
			helpers.assert_eq(subject.apply_emitted_combo(engine, "ctrl+c"), "not_arrow")
		end)
		with_switches({ "arrow_resets_word" }, function(subject, engine, calls)
			helpers.assert_eq(subject.apply_emitted_combo(engine, "Left"), "kept")
			helpers.assert_eq(calls, { "navigated()" })
		end)
	end)

	for _, binding in ipairs({ "tap_hold", "tap_hold__escape" }) do
		helpers.it("word reset engine calls, applies the command of " .. binding .. " under its option", function()
			with_switches({}, function(subject, engine, calls)
				helpers.assert_eq(subject.apply_tap_action(engine, binding), "word_start")
				helpers.assert_eq(calls, { "reset(true,nil,navigation)" })
			end)
			with_switches({ "tap_hold_resets_word" }, function(subject, engine, calls)
				helpers.assert_eq(subject.apply_tap_action(engine, binding), "kept")
				helpers.assert_eq(calls, { "navigated()" })
			end)
		end)
	end
end)

helpers.describe("word reset engine calls: recognition and focus", function()
	helpers.it("word reset engine calls, recognizes each shipped browser by its application id", function()
		with_switches({}, function(subject)
			for _, id in ipairs({ "firefox", "firefox-esr", "librewolf", "waterfox", "chromium", "chromium-browser",
				"chromium-browse", "google-chrome", "chrome", "brave", "brave-browser", "vivaldi", "vivaldi-stable",
				"opera", "microsoft-edge", "epiphany", "falkon", "floorp", "zen", "org.mozilla.Firefox" }) do
				helpers.assert_true(subject.is_browser_app(id), id)
			end
			for _, id in ipairs({ "kitty", "", "firefox.editor" }) do
				helpers.assert_eq(subject.is_browser_app(id), false, id)
			end
			helpers.assert_eq(subject.is_browser_app(nil), false)
		end)
	end)

	helpers.it("word reset engine calls, forgets the last keystroke so no pause is measured", function()
		World.run("[hotstrings]\nidle_reset_seconds = 1\n",
			{ ["core.logger.engine.monotonic"] = { resolution_ms = function() return 0 end } }, function(subject)
			subject.observe_key(0)
			subject.forget_last_key()
			helpers.assert_eq(subject.observe_key(60000), false)
		end)
	end)

	helpers.it("word reset engine calls, refuses a focus change that lacks its probes", function()
		with_switches({}, function(subject)
			local function refusal(change)
				local ok, problem = pcall(subject.focus_change_effect, change)
				helpers.assert_eq(ok, false)
				return tostring(problem)
			end
			helpers.assert_contains(refusal(nil), "focus_change_effect needs a change")
			local probe = function() return true end
			for _, change in ipairs({ { moved = true, protected = probe }, { moved = true, admitted = probe } }) do
				helpers.assert_contains(refusal(change), "needs its protected and admitted probes")
			end
		end)
	end)
end)

return helpers
