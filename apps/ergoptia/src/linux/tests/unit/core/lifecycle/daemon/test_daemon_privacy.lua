--- tests/unit/core/lifecycle/daemon/test_daemon_privacy.lua

--- ==============================================================================
--- MODULE: What The Running Daemon Never Reads
--- DESCRIPTION:
--- A secret field, a password application and a refused press: what typing
--- there leaves out of the screen rewrites, the metrics, the AI and the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local BTW = { { trigger = "btw", replacement = "by the way", auto_expand = true } }

local function with(names, facts, body)
	facts.prepare = Optional.with(names)
	World.ready(facts, body)
end

local function reasons(world)
	local out = {}
	for _, call in ipairs(world.called("typed_input_withheld.record")) do out[#out + 1] = call[1] end
	return out
end

helpers.describe("a field that admits no automation", function()
	helpers.it("expands nothing and records only that keys were held back", function()
		with({ "prediction" }, { mappings = BTW, admitted = false }, function(world)
			world.type("btw")
			helpers.assert_eq(world.screen, "btw")
			helpers.assert_eq(world.count("keys.on_keydown"), 0)
			helpers.assert_eq(world.count("keys.record_roi_text"), 0)
			helpers.assert_eq(world.count("keys.record_physical_key"), 0)
			helpers.assert_eq(world.count("prediction.on_char"), 0)
			helpers.assert_eq(reasons(world), { "press_not_admitted", "press_not_admitted", "press_not_admitted" })
			helpers.assert_true(world.count("keys.discard_roi") >= 3)
			helpers.assert_eq(world.engine:current_buffer(), "")
		end)
	end)

	helpers.it("judges a character without a press by the field as it is now", function()
		World.ready({ mappings = BTW, admitted = false }, function(world)
			world.cb.onChar("b", 30)
			helpers.assert_eq(reasons(world), { "field_not_admitted" })
			helpers.assert_eq(world.engine:current_buffer(), "")
			world.admitted = true
			world.cb.onChar("b", 30)
			helpers.assert_eq(world.engine:current_buffer(), "b")
		end)
	end)

	helpers.it("holds a press's verdict for its own character only", function()
		World.ready({}, function(world)
			world.admitted = false
			world.cb.onPhysical(30, "a", "a", 1)
			world.admitted = true
			world.cb.onChar("a", 30)
			helpers.assert_eq(world.engine:current_buffer(), "", "refused when pressed")
			world.cb.onChar("a", 30)
			helpers.assert_eq(world.engine:current_buffer(), "a", "used up")
			world.admitted = false
			world.cb.onPhysical(30, "a", "a", 1)
			world.admitted = true
			world.cb.onChar("b", 31)
			helpers.assert_eq(world.engine:current_buffer(), "ab", "another key's verdict does not apply")
		end)
	end)

	helpers.it("expands in the window mode, without metrics, AI or a remembered word", function()
		with({ "prediction" }, { mappings = BTW, mode = "window" }, function(world)
			world.forget()
			world.type("btw")
			helpers.assert_eq(world.screen, "by the way")
			for _, name in ipairs({ "keys.on_keydown", "keys.record_roi_text", "keys.record_hotstring",
				"keys.record_physical_key", "prediction.on_char" }) do
				helpers.assert_eq(world.count(name), 0, name)
			end
			helpers.assert_true(world.count("keys.discard_roi") >= 3)
		end)
		World.ready({ mappings = BTW, mode = "window" }, function(world)
			world.cb.onChar("b", 30)
			helpers.assert_eq(world.count("keys.on_keydown"), 0, "without a press either")
		end)
		World.ready({}, function(world)
			world.cb.onChar("b", 30)
			helpers.assert_eq(world.count("keys.on_keydown"), 1)
		end)
	end)
end)

helpers.describe("a field that admits no automation (2)", function()
	helpers.it("records a bare Tab's word only from an admitted field, then withdraws it", function()
		for _, case in ipairs({ { {}, true, 1 }, { {}, false, 1 }, { { blocked = true }, false, 0 } }) do
			World.ready(case[1], function(world)
				world.forget()
				if case[2] then world.key("\t", 15) else world.cb.onChar("\t", 15) end
				helpers.assert_eq(world.count("keys.record_roi_text"), case[3])
				helpers.assert_eq(world.count("guard.invalidate"), 1)
				helpers.assert_eq(world.count("keys.on_keydown"), 0)
			end)
		end
		World.ready({}, function(world)
			world.admitted = false
			world.cb.onPhysical(15, "tab", "\t", 1)
			world.cb.onChar("\t", 15)
			helpers.assert_eq(world.count("keys.record_roi_text"), 0, "the Tab press itself was refused")
			world.cb.onChar("\t", 15)
			helpers.assert_eq(world.count("keys.record_roi_text"), 1, "and its verdict is used up")
		end)
	end)
end)

local function press(world, code, value) world.cb.onPhysical(code or 30, "key", nil, value or 1, "dev0") end

helpers.describe("the physical keys", function()
	helpers.it("counts a press for the application in front, with its chord and role", function()
		World.ready({ held = { ctrl = true }, roles = { [30] = "ctrl" } }, function(world)
			world.forget()
			press(world)
			local record = world.called("keys.record_physical_key")[1]
			helpers.assert_eq({ record[1], record[2], record[3], record[4], record[5] },
				{ "Unknown", 30, world.now, true, "ctrl" })
			helpers.assert_eq(world.count("keys.unsuppress"), 1)
			helpers.assert_eq(world.count("taphold.copy"), 1)
		end)
		for held, shortcut in pairs({ alt = true, meta = true, altgr = false, shift = false }) do
			World.ready({ held = { [held] = true } }, function(world)
				press(world)
				helpers.assert_eq(world.called("keys.record_physical_key")[1][4], shortcut, held)
			end)
		end
	end)

	helpers.it("counts a release, but not while paused, and nothing for a repeat", function()
		World.ready({}, function(world)
			press(world, 29, 0)
			helpers.assert_eq(world.called("keys.record_physical_release")[1][1], 29)
			press(world, 29, 2)
			helpers.assert_eq(world.count("keys.record_physical_release"), 1)
			helpers.assert_eq(world.count("keys.record_physical_key"), 0)
			world.script.toggle_pause()
			press(world, 29, 0)
			press(world, 29, 1)
			helpers.assert_eq(world.count("keys.record_physical_release"), 1)
			helpers.assert_eq(world.count("keys.record_physical_key"), 0)
		end)
	end)

	helpers.it("suppresses a password application's presses", function()
		World.ready({ unrecorded = { Unknown = true } }, function(world)
			world.forget()
			press(world)
			helpers.assert_eq(world.count("keys.suppress"), 1)
			helpers.assert_eq(world.count("keys.unsuppress"), 0)
		end)
	end)

	helpers.it("counts a media key under its identity, never on the heatmap", function()
		World.ready({ media = { [113] = "mute" } }, function(world)
			press(world, 113)
			local record = world.called("keys.record_media_press")[1]
			helpers.assert_eq({ record[1], record[2], record[3] }, { "Unknown", 113, "dev0" })
			helpers.assert_eq(world.count("keys.record_physical_key"), 0)
		end)
	end)

	helpers.it("releases the gestures' click hold on any press", function()
		with({ "gestures" }, {}, function(world)
			press(world)
			press(world, 30, 0)
			helpers.assert_eq(world.count("gestures.release_clicks_on_activity"), 1)
		end)
	end)
end)

local function held(world, code) world.cb.onHold(code or 30, 120, "dev0") end

helpers.describe("how long a key was held", function()
	helpers.it("is counted for the application in front, or as a media key", function()
		World.ready({ media = { [113] = "mute" } }, function(world)
			held(world)
			helpers.assert_eq(world.called("keys.record_hold")[1], { "Unknown", 30, 120 })
			held(world, 113)
			helpers.assert_eq(world.called("keys.record_media_release")[1], { 113, "dev0", 120 })
			helpers.assert_eq(world.count("keys.record_hold"), 1)
		end)
	end)

	helpers.it("is dropped in a secret field", function()
		World.ready({ blocked = true }, function(world)
			held(world)
			helpers.assert_eq(world.count("keys.record_hold"), 0)
		end)
	end)

	helpers.it("has no accounting token while paused or once the metrics moved on", function()
		World.ready({}, function(world)
			helpers.assert_eq(world.cb.onHoldAdmission(), "token")
			world.script.toggle_pause()
			helpers.assert_eq(world.cb.onHoldAdmission(), nil)
			world.script.toggle_pause()
			package.loaded["metrics.engine.keystats"].hold_accounting_token = function() return "successor" end
			helpers.assert_eq(world.cb.onHoldAdmission(), nil)
		end)
	end)
end)

helpers.describe("control keys and the typing ledger", function()
	helpers.it("records a Backspace as a correction, once, and a marker key as its marker", function()
		World.ready({ markers = { escape = "ESC" } }, function(world)
			world.control("backspace", nil, 14)
			local record = world.called("keys.record_correction")[1]
			helpers.assert_eq({ record[1], record[2] }, { "Unknown", world.now })
			world.control("escape", nil, 1)
			local marker = world.called("keys.record_marker")[1]
			helpers.assert_eq({ marker[1], marker[2], marker[4] }, { "Unknown", "ESC", 1 })
			helpers.assert_eq(world.count("keys.record_correction"), 1)
			helpers.assert_eq(world.count("keys.record_roi_key"), 2)
		end)
	end)

	for name, facts in pairs({ ["the press was refused"] = { admitted = false },
		["the field is secret"] = { blocked = true }, ["paused"] = { restore_paused = true } }) do
		helpers.it("keeps the word metrics out when " .. name, function()
			World.ready(facts, function(world)
				world.control("backspace", nil, 14)
				helpers.assert_eq(world.count("keys.record_roi_key"), 0)
				helpers.assert_true(world.count("keys.discard_roi") > 0)
			end)
		end)
	end

	helpers.it("takes the press's own verdict over the current one for the ledger", function()
		World.ready({ blocked = true }, function(world)
			world.control("backspace", nil, 14)
			helpers.assert_eq(world.count("keys.record_correction"), 1, "admitted when pressed")
		end)
		World.ready({}, function(world)
			world.admitted = false
			world.control("backspace", nil, 14)
			helpers.assert_eq(world.count("keys.record_correction"), 0, "refused when pressed")
			world.blocked = false
			world.control("backspace")
			helpers.assert_eq(world.count("keys.record_correction"), 1, "a repeat reads the field as it is")
			world.blocked = true
			world.control("backspace")
			helpers.assert_eq(world.count("keys.record_correction"), 1)
		end)
		World.ready({ blocked = true }, function(world)
			world.admitted = true
			world.cb.onPhysical(30, "a", "a", 1)
			world.control("backspace")
			helpers.assert_eq(world.count("keys.record_correction"), 0, "another key's verdict is not its own")
		end)
	end)

	helpers.it("records an unnamed key nowhere", function()
		World.ready({}, function(world)
			world.control("f5")
			helpers.assert_eq(world.count("keys.record_correction"), 0)
			helpers.assert_eq(world.count("keys.record_marker"), 0)
		end)
	end)

	helpers.it("suppresses a password application's corrections", function()
		World.ready({ unrecorded = { Unknown = true } }, function(world)
			world.forget()
			world.control("backspace")
			helpers.assert_eq(world.count("keys.suppress"), 1)
		end)
	end)
end)

local function gated(facts, body)
	facts.prepare = function(world)
		local new = require("platform.input.capture_gate").new
		package.loaded["platform.input.capture_gate"] = { new = function(options)
			world.gate = new(options); return world.gate
		end }
		Optional.with({ "preview", "overlay", "prediction" })(world)
	end
	facts.mappings = BTW
	World.ready(facts, body)
end

helpers.describe("a capture that blocks text", function()
	helpers.it("drops everything pending and reads nothing until it ends", function()
		gated({}, function(world)
			world.type("bt")
			world.forget()
			world.gate.acquire("window", 1)
			for _, name in ipairs({ "keys.cancel_hold_intervals", "guard.invalidate", "preview.hide",
				"overlay.hide", "prediction.cancel" }) do
				helpers.assert_true(world.count(name) >= 1, name)
			end
			helpers.assert_eq(world.engine:current_buffer(), "")
			world.type("btw")
			helpers.assert_eq(world.engine:current_buffer(), "")
			helpers.assert_eq(world.count("keys.on_keydown"), 0)
			world.gate.release("window", 1)
			world.cb.onHold(30, 100)
			helpers.assert_eq(world.count("keys.record_hold"), 0, "a key pressed under it is never measured")
		end)
	end)

	helpers.it("measures again a key pressed after it", function()
		gated({}, function(world)
			world.gate.acquire("window", 1)
			world.cb.onPhysical(30, "a", "a", 1)
			world.gate.release("window", 1)
			world.cb.onPhysical(30, "a", "a", 1)
			world.cb.onHold(30, 100)
			helpers.assert_eq(world.count("keys.record_hold"), 1)
		end)
		gated({}, function(world)
			world.gate.acquire("window", 1)
			world.cb.onPhysical(30, "a", "a", 1)
			world.cb.onHold(30, 100)
			world.gate.release("window", 1)
			world.cb.onHold(30, 100)
			helpers.assert_eq(world.count("keys.record_hold"), 1, "the drop is spent once")
		end)
	end)

	helpers.it("still shows the game keys and the sequences every press", function()
		gated({}, function(world)
			world.gate.acquire("window", 1)
			world.forget()
			world.cb.onPhysical(30, "a", "a", 1)
			world.cb.onPhysical(30, "a", "a", 0)
			helpers.assert_eq(world.count("game.physical"), 2)
			helpers.assert_eq(world.count("sequences.on_physical"), 2)
			helpers.assert_eq(world.count("input_activity.note_press"), 1)
			helpers.assert_eq(world.called("owed_restore.before_press"), { { 30 } })
		end)
	end)
end)
