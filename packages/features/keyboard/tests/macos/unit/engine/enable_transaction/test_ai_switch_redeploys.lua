--- tests/unit/keyboard/engine/enable_transaction/test_ai_switch_redeploys.lua

--- ==============================================================================
--- MODULE: The Rules Follow The AI Switch
--- DESCRIPTION:
--- A key of one keyboard bound to an AI action is a key again while the AI is
--- off. Karabiner holds the rules, so flipping the switch must deploy them anew,
--- with no restart, and only when a binding depends on it.
---
--- ROOT CAUSE ENCODED:
--- Nothing under the remap engine listened to the switch: its rules kept what
--- they were built with until something else rebuilt them.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_fixture = require("tests.support.remap_transaction_fixture")

local ENGINE, GATE, RELAY = "ai.engine.prediction.engine", "shortcuts.engine.ai_actions", "keyboard.engine.runtime.relayed_actions"
local AI = "llm_generate_prediction"

--- Runs body(remap, calls, user) over the real remap engine.
--- @param tap string What the one key set apart runs; "" for no keyboard apart.
--- @param options table|nil The fixture's own.
--- @param body function user = { on = the switch, say(on) tells it, flip(on) and deploy()
---   also let the rules go live, settle(), keyboards, held = hotkeys held }.
local function with_remap(tap, options, body)
	helpers.with_fresh_modules({ ENGINE, GATE, RELAY }, function()
		with_fixture(function(fixture)
			local asked = { skip_init = true }
			for field, value in pairs(options or {}) do asked[field] = value end
			local remap, calls = fixture.load_enabled_remap(asked)
			local user = { on = true, held = 0 }
			user.keyboards = tap ~= "" and { built_in = { keys = { KeyA = { tap = tap, hold = "none" } }, definitions = {}, chords = {} } } or nil
			local config = package.loaded["keyboard.engine.runtime.config"]
			local load = config.load_user_config
			config.load_user_config = function(...)
				local loaded = load(...)
				loaded.keyboards_apart = user.keyboards
				return loaded
			end
			package.loaded["gestures.engine.actions"] = { get_hotstring_action_choices = function()
				return { { value = AI }, { value = "track_play" } }
			end }
			local registrar = package.loaded["platform.input.hotkey_registrar"]
			registrar.bind = function(chord) user.held = user.held + 1 return { chord = chord } end
			registrar.unbind = function(handle)
				if type(handle) == "table" and handle.chord then user.held = user.held - 1 end
				return true
			end
			package.loaded[ENGINE] = { get_llm_enabled = function()
				if user.on == "unreadable" then error("no switch") end
				return user.on
			end }
			-- What the prediction engine does once a switch is committed.
			function user.say(on)
				user.on = on
				local gate = rawget(package.loaded, GATE)
				if gate then gate.notify() end
			end
			-- Lets the rules just asked for go live.
			function user.settle()
				if calls.start_paused_callback then calls.deliver_ready() end
				if #calls.resume_callbacks > 0 then calls.deliver_resumed() end
			end
			function user.flip(on)
				user.say(on)
				user.settle()
			end
			helpers.assert_eq(remap.init({ expand_path = function(path) return path end }), true)
			-- No generation runs yet, as when the app starts.
			calls.build, calls.lease_phase = 0, "prepared"
			function user.deploy()
				local accepted = remap.regenerate()
				user.settle()
				return accepted
			end
			body(remap, calls, user)
		end)
	end)
end

helpers.describe("flipping the AI switch redeploys the rules (karabiner-ai-switch)", function()
	helpers.it("once a flip, and holds the relay's hotkeys only while it is on", function()
		with_remap(AI, nil, function(remap, calls, user)
			helpers.assert_eq(user.deploy(), true)
			helpers.assert_eq({ calls.build, calls.deploy, user.held }, { 1, 1, 11 })
			user.flip(false)
			helpers.assert_eq({ calls.build, calls.deploy, user.held }, { 2, 2, 0 })
			user.flip(false)
			helpers.assert_eq(calls.build, 2, "the rules already say it")
			user.flip(true)
			helpers.assert_eq({ calls.build, calls.deploy, user.held }, { 3, 3, 11 })
		end)
	end)

	helpers.it("not when no key depends on it, and from the build where one does", function()
		for _, tap in ipairs({ "", "track_play" }) do
			with_remap(tap, nil, function(remap, calls, user)
				user.deploy()
				user.flip(false)
				user.flip(true)
				helpers.assert_eq(calls.build, 1, "tap: " .. tap)
			end)
		end
		with_remap("track_play", nil, function(remap, calls, user)
			user.deploy()
			user.keyboards.built_in.chords[1] = { name = "ctrl_KeyA", tap = AI }
			user.deploy()
			user.flip(false)
			helpers.assert_eq(calls.build, 3, "a chord depends on it now")
			user.keyboards.built_in.chords[1] = nil
			user.deploy()
			user.flip(true)
			helpers.assert_eq(calls.build, 4, "and no longer does")
		end)
	end)

	helpers.it("once the rules are live when it was flipped while they went live", function()
		with_remap(AI, nil, function(remap, calls, user)
			remap.regenerate()
			calls.deliver_ready()
			helpers.assert_eq(calls.lease_phase, "resuming")
			user.say(false)
			helpers.assert_eq(calls.build, 1, "rules going live are not replaced")
			user.settle()
			helpers.assert_eq({ calls.build, calls.deploy, user.held }, { 2, 2, 0 })
			user.settle()
			helpers.assert_eq(calls.build, 2)
		end)
	end)

	helpers.it("at its next word when the last rules could not be written", function()
		with_remap(AI, nil, function(_, calls, user)
			user.deploy()
			calls.deploy_override = function() return false, "disk full" end
			user.flip(false)
			helpers.assert_eq(calls.build, 2, "asked once, not in a loop")
			calls.deploy_override = nil
			calls.finish_stop(true)
			user.flip(false)
			helpers.assert_eq({ calls.build, calls.deploy }, { 3, 3 })
			user.flip(false)
			helpers.assert_eq(calls.build, 3)
		end)
	end)

	helpers.it("not before the first build, which reads the switch itself", function()
		with_remap(AI, nil, function(_, calls, user)
			user.flip(false)
			helpers.assert_eq(calls.build, 0)
		end)
	end)

	helpers.it("not when it cannot be read", function()
		with_remap(AI, nil, function(remap, calls, user)
			user.deploy()
			user.flip("unreadable")
			helpers.assert_eq({ calls.build, user.held }, { 1, 11 }, "the bindings stay")
		end)
	end)
end)

helpers.describe("the AI switch while the remap is quiet (karabiner-ai-switch-quiet)", function()
	helpers.it("deploys nothing while paused, and is followed again afterwards", function()
		with_remap(AI, nil, function(_, calls, user)
			user.deploy()
			calls.set_paused(true)
			user.flip(false)
			helpers.assert_eq({ calls.build, calls.deploy }, { 1, 1 })
			calls.set_paused(false)
			user.flip(false)
			helpers.assert_eq(calls.build, 2, "the rules still held the old switch")
		end)
	end)

	helpers.it("deploys nothing while the integration is off", function()
		with_remap(AI, { initially_enabled = false }, function(_, calls, user)
			user.deploy()
			user.flip(false)
			helpers.assert_eq(calls.build, 0)
		end)
		with_remap(AI, nil, function(remap, calls, user)
			user.deploy()
			helpers.assert_eq(remap.set_enabled(false), true)
			calls.finish_stop(true)
			helpers.assert_eq(remap.get_enabled(), false)
			user.flip(false)
			helpers.assert_eq(calls.build, 1)
		end)
	end)

	helpers.it("is no longer told once the remap stopped", function()
		with_remap(AI, nil, function(remap, calls, user)
			user.deploy()
			local gate, told = package.loaded[GATE], {}
			local subscribe, unsubscribe = gate.subscribe, gate.unsubscribe
			gate.subscribe = function(name, listener) told[name] = true return subscribe(name, listener) end
			gate.unsubscribe = function(name) told[name] = nil return unsubscribe(name) end
			user.flip(false)
			helpers.assert_true(next(told) ~= nil, "the remap listens")
			calls.lease_phase = "idle"
			helpers.assert_eq(remap.teardown_local(), true)
			helpers.assert_nil(next(told), "nobody listens for a stopped remap")
			user.flip(true)
			helpers.assert_eq(calls.build, 2)
		end)
	end)
end)
