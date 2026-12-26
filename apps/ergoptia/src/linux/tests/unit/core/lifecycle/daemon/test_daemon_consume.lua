--- tests/unit/core/lifecycle/daemon/test_daemon_consume.lua

--- ==============================================================================
--- MODULE: Keys The Running Daemon Keeps From The Application
--- DESCRIPTION:
--- The order in which the daemon's owners may claim a grabbed press, what each
--- one is allowed to do while paused or in a dry run, and wrap-on-type.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local DRY = { "--device", "/d", "--config", "/c", "--dry-run" }

local function with(names, facts, body)
	facts.prepare = Optional.with(names)
	World.ready(facts, body)
end

local function press(world, detail) return world.cb.onConsume(detail or { code = 30, key = "a", mods = {} }) end

helpers.describe("who claims a grabbed press", function()
	for _, case in ipairs({ { "the game resync", { resync = true } }, { "a script chord", { script_takes = true } },
		{ "a tap key", { tap_takes = true } }, { "a dictionary completion", { dictionary_takes = true } },
		{ "the AI offer", { prediction_takes = true } }, { "a bound slot", { slot_takes = true } } }) do
		helpers.it("gives it to " .. case[1], function()
			with({ "prediction" }, case[2], function(world)
				helpers.assert_eq(press(world), true)
			end)
		end)
	end

	helpers.it("leaves a press nothing claims", function()
		with({ "prediction" }, {}, function(world)
			helpers.assert_eq(press(world), false)
			helpers.assert_eq(world.called("prediction.note_user_activity")[1][1], "keystroke")
		end)
	end)

	helpers.it("gives a game only the resync and the script chords", function()
		World.ready({ gaming = true, tap_takes = true, slot_takes = true, wrap_takes = true }, function(world)
			helpers.assert_eq(press(world), false)
			world.script_takes = true
			helpers.assert_eq(press(world), true)
		end)
	end)

	helpers.it("ends the selection window when a tap key takes the press", function()
		World.ready({ tap_takes = true }, function(world)
			world.forget()
			press(world)
			helpers.assert_eq(world.count("wrap.end"), 1)
		end)
	end)

	helpers.it("repeats an accented shortcut only while capture admits it", function()
		World.ready({ accented = true }, function(world)
			local claim = press(world)
			helpers.assert_eq(claim.consume, true)
			helpers.assert_eq(type(claim.repeat_callback), "function")
		end)
	end)

	helpers.it("claims nothing while a capture blocks text", function()
		World.ready({ script_takes = true, prepare = function(world)
			local new = require("platform.input.capture_gate").new
			package.loaded["platform.input.capture_gate"] = { new = function(options)
				world.gate = new(options); return world.gate
			end }
		end }, function(world)
			world.gate.acquire("window", 1)
			helpers.assert_eq(press(world), nil)
		end)
	end)

	helpers.it("types an emulated key in place, ending the selection window", function()
		World.ready({ emulated = { true } }, function(world)
			world.forget()
			helpers.assert_eq(press(world), true)
			helpers.assert_eq(world.count("wrap.end"), 1)
		end)
	end)

	helpers.it("lets an emulated held key own its repeat, release and follow-up", function()
		local released = function() end
		World.ready({ emulated = { true, function() return "again" end, released, { code = 7, after = function() return "after" end } } },
			function(world)
				local claim = press(world)
				helpers.assert_eq({ claim.consume, claim.hold_code, claim.release_callback }, { true, 7, released })
				helpers.assert_eq(claim.repeat_callback(), "again")
				helpers.assert_eq(claim.after_hold(), "after")
			end)
		World.ready({ emulated = { true, function() end } }, function(world)
			local claim = press(world)
			helpers.assert_eq({ claim.hold_code, claim.after_hold }, {})
		end)
	end)
end)

helpers.describe("who claims a grabbed press (2)", function()
	helpers.it("lets wrap-on-type take the press last", function()
		World.ready({ wrap_takes = true }, function(world)
			helpers.assert_eq(press(world), true)
		end)
	end)
end)

local DETAIL = { code = 31, key = "s", mods = { ctrl = true } }

local function offered(world) return world.called("slot.consume")[1] end

helpers.describe("a shortcut slot claiming the press", function()
	helpers.it("is offered the emulated letter, leaving the hook's detail alone", function()
		World.ready({ chord_key = "a", slot_takes = true }, function(world)
			press(world, DETAIL)
			local detail = offered(world)[1]
			helpers.assert_eq({ detail.key, detail.code, DETAIL.key }, { "a", 31, "s" })
		end)
		World.ready({ slot_takes = true }, function(world)
			press(world, DETAIL)
			helpers.assert_eq(offered(world)[1], DETAIL)
		end)
	end)

	helpers.it("records the chord it took, not while paused", function()
		World.ready({ slot_takes = true }, function(world)
			press(world, DETAIL)
			local record = world.called("keys.record_shortcut")[1]
			helpers.assert_eq({ record[1], record[2], record[3] }, { "Unknown", "chord:s", world.now })
			world.script.toggle_pause()
			press(world, DETAIL)
			helpers.assert_eq(world.count("keys.record_shortcut"), 1)
		end)
	end)

	for name, case in pairs({ ["an ordinary run"] = { {}, false }, ["shortcuts off"] = { { shortcuts_on = false }, true },
		["a dry run"] = { { args = DRY }, true }, ["a pause"] = { { restore_paused = true }, true } }) do
		helpers.it("is limited to the script slots by " .. name, function()
			with({ "shortcuts" }, case[1], function(world)
				press(world, DETAIL)
				helpers.assert_eq(offered(world)[2].only_script, case[2])
				local admission = offered(world)[2].admission()
				helpers.assert_eq(admission.paused, case[1].restore_paused == true)
				helpers.assert_eq(admission.master, case[1].shortcuts_on ~= false and case[1].args == nil)
				helpers.assert_eq(admission.inhibited, false)
			end)
		end)
	end

	helpers.it("is refused by a configuration the shortcuts did not admit", function()
		with({ "shortcuts" }, { shortcuts_admitted = false }, function(world)
			press(world, DETAIL)
			helpers.assert_eq(offered(world)[2].admission().master, false)
		end)
	end)

	helpers.it("runs what it deferred on the loop", function()
		World.ready({}, function(world)
			press(world, DETAIL)
			local ran = false
			world.deferred = {}
			offered(world)[2].defer(function() ran = true end)
			world.run_deferred()
			helpers.assert_true(ran)
		end)
	end)
end)

helpers.describe("what the other claimers are told", function()
	helpers.it("script chords and tap keys follow the pause and the dry run", function()
		with({ "shortcuts" }, {}, function(world)
			helpers.assert_eq(world.chords.is_paused(), false)
			helpers.assert_eq(world.tap_options.is_active(), true)
			helpers.assert_eq(world.accent_options == nil, true)
			world.script.toggle_pause()
			helpers.assert_eq(world.chords.is_paused(), true)
			helpers.assert_eq(world.tap_options.is_active(), false)
		end)
		with({ "shortcuts" }, { args = DRY }, function(world)
			helpers.assert_eq(world.chords.is_paused(), true)
			helpers.assert_eq(world.tap_options.is_active(), true)
			helpers.assert_eq(world.tap_options.is_active("copy"), false)
			helpers.assert_eq(world.tap_options.is_active("script_pause"), true)
		end)
		with({ "shortcuts" }, { shortcuts_on = false }, function(world)
			helpers.assert_eq(world.tap_options.is_active(), false)
		end)
		World.ready({}, function(world)
			helpers.assert_eq(world.tap_options.is_active(), false, "without a shortcuts manager")
		end)
	end)

	for _, case in ipairs({ { "admits an ordinary run", {}, true }, { "refuses a dry run", { args = DRY }, false },
		{ "refuses a pause", { restore_paused = true }, false }, { "refuses shortcuts off", { shortcuts_on = false }, false } }) do
		helpers.it("accented shortcuts: " .. case[1], function()
			with({ "shortcuts" }, case[2], function(world)
				press(world)
				helpers.assert_eq(world.accent_options.active(), case[3])
				helpers.assert_eq(world.accent_options.emulating({}), false)
			end)
		end)
	end

	helpers.it("the layout emulation types through the same text path, reading the same buffer", function()
		World.ready({ args = DRY }, function(world)
			helpers.assert_eq({ world.emulation.dry_run, world.emulation.is_paused() }, { true, false })
			world.emulation.dispatch_char("a", 30)
			helpers.assert_eq(world.emulation.typed_text(), "a")
		end)
		World.ready({}, function(world)
			helpers.assert_eq(world.emulation.dry_run, false)
		end)
	end)

	helpers.it("the ★ key source excludes a key a tap-hold or a tap key owns", function()
		local codes = require("tap_hold.engine.engine").KEY_CODES
		local id, code = next(codes)
		local facts = { hold_keys = { [id] = {} }, tap_hold_active = true, tap_list = { { id = "one", linux = 2 } },
			tap_actions = { one = "copy" } }
		with({ "shortcuts" }, facts, function(world)
			local admitted = world.star.direct_source_admitted
			helpers.assert_eq(admitted(code), false, "held by a tap-hold")
			helpers.assert_eq(admitted(2), false, "owned by a tap key")
			helpers.assert_eq(admitted(9999), true)
			world.hold_keys[id].enabled = false
			helpers.assert_eq(admitted(code), true)
			world.tap_actions.one = nil
			helpers.assert_eq(admitted(2), true)
			world.tap_actions.one, world.tap_hold_active = "copy", false
			world.hold_keys[id].enabled = true
			helpers.assert_eq(admitted(code), true)
			world.shortcuts_on = false
			helpers.assert_eq(admitted(2), true)
			world.shortcuts_on = true
			world.script.toggle_pause()
			helpers.assert_eq(admitted(2), true)
		end)
		World.ready({ tap_list = { { id = "one", linux = 2 } }, tap_actions = { one = "copy" } }, function(world)
			helpers.assert_eq(world.star.direct_source_admitted(2), true, "no shortcuts manager")
		end)
	end)
end)

local function wrapping(facts, body) with({ "shortcuts" }, facts, body) end

local function owner() return { current = function() return true end, cached = function() return true end } end

helpers.describe("wrapping a selection by typing a symbol", function()
	helpers.it("is active only in an ordinary editable field with the option on", function()
		wrapping({}, function(world) helpers.assert_eq(world.wrap.is_active(), true) end)
		for name, facts in pairs({ off = { shortcuts_on = false }, refused = { shortcuts_admitted = false },
			option = { wrap_on_type = false }, paused = { restore_paused = true }, secret = { blocked = true } }) do
			wrapping(facts, function(world) helpers.assert_eq(world.wrap.is_active(), false, name) end)
		end
		World.ready({}, function(world)
			helpers.assert_eq(world.wrap.is_active(), false)
			helpers.assert_eq(world.wrap.get_pair("("), nil)
		end)
		wrapping({}, function(world) helpers.assert_eq(world.wrap.get_pair("("), ")") end)
	end)

	helpers.it("types the wrapped text into the retained field and forgets the word", function()
		wrapping({}, function(world)
			world.type("abc")
			local attempts = 0
			local ok, attempted = world.wrap.type_text("(abc)", owner(), function() attempts = attempts + 1 end)
			helpers.assert_eq({ ok, attempted, attempts }, { true, true, 1 })
			local sent = world.injected[#world.injected]
			helpers.assert_eq({ sent.erase, sent.text, sent.private }, { 0, "(abc)", true })
			helpers.assert_eq(sent.destination.current() and sent.destination.cached(), true)
			helpers.assert_eq(world.engine:current_buffer(), "")
		end)
	end)

	helpers.it("keeps the word when the output was refused before anything was written", function()
		wrapping({ injection_result = { ok = false } }, function(world)
			world.type("abc")
			local ok, attempted = world.wrap.type_text("(abc)", owner(), "not a function")
			helpers.assert_eq({ ok, attempted }, { false, false })
			helpers.assert_eq(world.engine:current_buffer(), "abc")
		end)
		wrapping({ injection_result = { ok = false, payload_attempted = true } }, function(world)
			world.type("abc")
			local ok, attempted = world.wrap.type_text("(abc)", owner())
			helpers.assert_eq({ ok, attempted }, { false, true })
			helpers.assert_eq(world.engine:current_buffer(), "")
		end)
	end)

	helpers.it("raises what the injector raised", function()
		wrapping({ injection_error = "device gone" }, function(world)
			local ok, failure = pcall(world.wrap.type_text, "(a)", owner())
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("device gone", 1, true) ~= nil)
		end)
	end)

	for name, spoil in pairs({ ["in a dry run"] = { args = DRY }, ["without a field"] = { owner_available = false } }) do
		helpers.it("types nothing " .. name, function()
			wrapping(spoil, function(world)
				helpers.assert_eq(world.wrap.type_text("(a)", owner()), false)
				helpers.assert_eq(#world.injected, 0)
			end)
		end)
	end
end)

helpers.describe("wrapping a selection by typing a symbol (2)", function()
	helpers.it("types nothing for a selection that is no longer the one offered", function()
		wrapping({}, function(world)
			helpers.assert_eq(world.wrap.type_text("(a)", nil), false)
			helpers.assert_eq(world.wrap.type_text("(a)", { current = function() return true end }), false)
			helpers.assert_eq(world.wrap.type_text("(a)", { cached = function() return true end }), false)
			local gone = owner()
			gone.current = function() return false end
			helpers.assert_eq(world.wrap.type_text("(a)", gone), false)
			local once = owner()
			local answers = 0
			once.current = function() answers = answers + 1; return answers == 1 end
			helpers.assert_eq(world.wrap.type_text("(a)", once), false)
			helpers.assert_eq(#world.injected, 0)
		end)
	end)
end)
