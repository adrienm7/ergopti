--- tests/unit/core/lifecycle/daemon/test_daemon_controls.lua

--- ==============================================================================
--- MODULE: Editing Keys And Chords In The Running Daemon
--- DESCRIPTION:
--- What Backspace, Tab, the arrows, the chords and Escape do to the word being
--- typed, to the AI and to the typing ledger.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local function with(names, facts, body)
	facts.prepare = Optional.with(names)
	World.ready(facts, body)
end

--- Records what the engine tells the last-word memory about the caret.
local function remember(world)
	local moves = {}
	world.engine:attach_typed_word({ find = function() return nil end, backspace = function() end,
		leave = function(_, text, _, caret) moves[#moves + 1] = { text, caret } end,
		delete_word = function(_, text) moves[#moves + 1] = { text, "word_deleted" } end,
		restored = function() end, forget = function() end })
	return moves
end

helpers.describe("a Backspace and the other editing keys", function()
	helpers.it("removes one character of the word being typed", function()
		World.ready({}, function(world)
			world.type("abc")
			world.backspace()
			helpers.assert_eq(world.engine:current_buffer(), "ab")
			helpers.assert_true(world.logged("debug", "Control key 'backspace' — buffer edited."))
		end)
	end)

	helpers.it("forgets the word on an arrow, and keeps the AI aware of a navigation", function()
		with({ "prediction" }, {}, function(world)
			world.type("abc")
			world.control("left")
			helpers.assert_eq(world.engine:current_buffer(), "")
		end)
	end)

	helpers.it("treats a modified Tab as leaving the field", function()
		World.ready({}, function(world)
			world.type("abc")
			world.forget()
			world.control("tab", { mods = { alt = true } })
			helpers.assert_eq(world.count("guard.invalidate"), 1)
			helpers.assert_eq(world.count("dictionary.withdraw"), 1)
			helpers.assert_eq(world.logged("debug", "Control key"), false, "nothing more is applied")
		end)
	end)

	helpers.it("stops the user workflows on Escape, paused or not", function()
		World.ready({}, function(world)
			world.control("escape")
			world.control("left")
			helpers.assert_eq(world.count("workflows.on_escape"), 1)
			world.script.toggle_pause()
			world.control("escape")
			helpers.assert_eq(world.count("workflows.on_escape"), 2)
		end)
	end)

	helpers.it("edits nothing while paused", function()
		World.ready({}, function(world)
			world.type("abc")
			world.script.toggle_pause()
			world.forget()
			world.control("backspace")
			helpers.assert_eq(world.logged("debug", "Control key"), false)
		end)
	end)

	helpers.it("ends CapsWord as the key says, only while CapsWord runs", function()
		with({ "shortcuts" }, { caps_word = true }, function(world)
			world.control("left")
			helpers.assert_eq(world.called("shortcuts.caps_word_observe_control")[1][1], "left")
		end)
		for _, facts in ipairs({ { caps_word = false }, { caps_word = true, shortcuts_on = false } }) do
			with({ "shortcuts" }, facts, function(world)
				world.control("left")
				helpers.assert_eq(world.count("shortcuts.caps_word_observe_control"), 0)
			end)
		end
		with({ "shortcuts" }, { caps_word = true }, function(world)
			world.script.toggle_pause()
			world.control("left")
			helpers.assert_eq(world.count("shortcuts.caps_word_observe_control"), 0)
		end)
	end)
end)

helpers.describe("a Backspace and the other editing keys (2)", function()
	helpers.it("measures the idle pause from a control key too", function()
		World.ready({ mappings = { { trigger = "ab", replacement = "word", auto_expand = true, is_word = true } } },
			function(world)
				world.type("x")
				world.now = world.now + 3600000
				world.control("shortcut", { key = "c", mods = { ctrl = true } })
				world.forget()
				world.type("a")
				helpers.assert_eq(world.logged("debug", "Idle pause"), false)
			end)
	end)
end)

--- Sends one chord and says whether it was read as a text edit.
local function edits(app, key, mods)
	local seen
	with({ "prediction", "lifecycle" }, { foreground = { appId = app, windowTitle = "w" } }, function(world)
		world.type("abc")
		world.control("shortcut", { key = key, mods = mods })
		seen = { world.count("prediction.withdraw"), world.engine:ai_context():text() == "" }
	end)
	return seen
end

local CTRL = { ctrl = true }

helpers.describe("the AI withdraws its offer when the text moves under it", function()
	for _, key in ipairs({ "backspace", "escape", "home", "end", "pageup", "pagedown", "up", "down", "left",
		"right", "delete", "insert", "enter" }) do
		helpers.it("on " .. key, function()
			with({ "prediction" }, {}, function(world)
				world.control(key)
				helpers.assert_eq(world.count("prediction.withdraw"), 1)
			end)
		end)
	end

	helpers.it("not on a function key", function()
		with({ "prediction" }, {}, function(world)
			world.control("f5")
			helpers.assert_eq(world.count("prediction.withdraw"), 0)
		end)
	end)

	helpers.it("on the chords that paste, cut, undo, redo or select", function()
		for _, key in ipairs({ "v", "z", "x", "y", "a" }) do
			helpers.assert_eq(edits("editor", key, CTRL), { 1, true }, "Ctrl+" .. key)
		end
		for _, key in ipairs({ "v", "z" }) do
			helpers.assert_eq(edits("editor", key, { ctrl = true, shift = true }), { 1, true }, "Ctrl+Shift+" .. key)
		end
	end)

	helpers.it("on a terminal's line edits, which mean something else elsewhere", function()
		for _, key in ipairs({ "u", "h", "k", "w", "b", "f", "e", "d", "t", "p", "n", "j", "m" }) do
			helpers.assert_eq(edits("gnome-terminal", key, CTRL), { 1, true }, "Ctrl+" .. key .. " in a terminal")
			helpers.assert_eq(edits("editor", key, CTRL)[1], 0, "Ctrl+" .. key .. " in an editor")
		end
		for _, key in ipairs({ "b", "f", "d" }) do
			helpers.assert_eq(edits("gnome-terminal", key, { alt = true }), { 1, true }, "Alt+" .. key)
			helpers.assert_eq(edits("editor", key, { alt = true })[1], 0, "Alt+" .. key .. " in an editor")
		end
	end)

	helpers.it("not on a chord that leaves the text alone", function()
		for _, chord in ipairs({ { "c", CTRL }, { "s", CTRL }, { "g", { alt = true } },
			{ "v", { ctrl = true, alt = true } }, { "v", { ctrl = true, meta = true } },
			{ "v", { ctrl = true, altgr = true } }, { "x", { ctrl = true, shift = true } },
			{ "y", { ctrl = true, shift = true } }, { "a", { ctrl = true, shift = true } },
			{ "u", { ctrl = true, shift = true } }, { "v", {} } }) do
			helpers.assert_eq(edits("gnome-terminal", chord[1], chord[2])[1], 0, chord[1])
		end
		for _, extra in ipairs({ "ctrl", "meta", "altgr", "shift" }) do
			local mods = { alt = true }
			mods[extra] = true
			if extra ~= "ctrl" then
				helpers.assert_eq(edits("gnome-terminal", "d", mods)[1], 0, "Alt+" .. extra .. "+d")
			end
		end
	end)
end)

local CHORD = { key = "t", mods = { ctrl = true } }

helpers.describe("the user's chords", function()
	helpers.it("records the chord and runs the binding", function()
		with({ "shortcuts" }, {}, function(world)
			world.control("shortcut", CHORD)
			local record = world.called("keys.record_shortcut")[1]
			helpers.assert_eq({ record[1], record[2] }, { "Unknown", "chord:t" })
			helpers.assert_eq(world.called("slot.dispatch")[1], { CHORD, { only_script = false } })
			helpers.assert_true(world.count("guard.invalidate") == 0)
		end)
	end)

	for name, facts in pairs({ ["shortcuts are off"] = { shortcuts_on = false },
		["the run is dry"] = { args = { "--device", "/d", "--config", "/c", "--dry-run" } } }) do
		helpers.it("runs only the script chords when " .. name .. ", and still records", function()
			with({ "shortcuts" }, facts, function(world)
				world.control("shortcut", CHORD)
				helpers.assert_eq(world.called("slot.dispatch")[1][2], { only_script = true })
				helpers.assert_eq(world.count("keys.record_shortcut"), 1)
			end)
		end)
	end

	helpers.it("runs only the script chords without a shortcuts manager", function()
		World.ready({}, function(world)
			world.control("shortcut", CHORD)
			helpers.assert_eq(world.called("slot.dispatch")[1][2], { only_script = true })
		end)
	end)

	helpers.it("records nothing while paused, and still lets the script chords through", function()
		with({ "shortcuts" }, {}, function(world)
			world.script.toggle_pause()
			world.control("shortcut", CHORD)
			helpers.assert_eq(world.count("keys.record_shortcut"), 0)
			helpers.assert_eq(world.called("slot.dispatch")[1][2], { only_script = true })
		end)
	end)

	for name, chord in pairs({ ["a paste"] = { "v", "paste" }, ["a copy"] = { "c", "copy" } }) do
		helpers.it("counts " .. name .. " for the clipboard metrics", function()
			World.ready({}, function(world)
				world.control("shortcut", { key = chord[1], mods = { ctrl = true } })
				local record = world.called("keys.record_clipboard_chord")[1]
				helpers.assert_eq({ record[1], record[2], record[4] }, { "Unknown", chord[2], false })
			end)
		end)
	end

	for name, facts in pairs({ ["paused"] = { restore_paused = true }, ["in a secret field"] = { blocked = true } }) do
		helpers.it("marks a clipboard chord as excluded " .. name, function()
			World.ready(facts, function(world)
				world.control("shortcut", { key = "v", mods = { ctrl = true } })
				helpers.assert_eq(world.called("keys.record_clipboard_chord")[1][4], true)
			end)
		end)
	end

	helpers.it("reads the Shift, Alt and other modifiers of a clipboard chord", function()
		World.ready({}, function(world)
			world.control("insert", { mods = { shift = true } })
			world.control("insert", { mods = { ctrl = true } })
			local records = world.called("keys.record_clipboard_chord")
			helpers.assert_eq({ records[1] and records[1][2], records[2] and records[2][2] }, { "paste", "copy" })
			world.forget()
			world.control("shortcut", { key = "v", mods = { ctrl = true, meta = true } })
			world.control("shortcut", { key = "v", mods = { ctrl = true, altgr = true } })
			world.control("shortcut", { key = "v", mods = { ctrl = true, alt = true } })
			world.control("shortcut", { key = "v", mods = {} })
			helpers.assert_eq(world.count("keys.record_clipboard_chord"), 0)
		end)
	end)
end)
