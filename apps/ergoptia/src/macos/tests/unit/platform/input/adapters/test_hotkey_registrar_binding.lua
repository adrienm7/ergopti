--- tests/unit/platform/input/adapters/test_hotkey_registrar_binding.lua

--- ==============================================================================
--- MODULE: Hotkey Registrar Binding
--- DESCRIPTION:
--- What a chord must be to reach macOS, what the caller learns when it does not,
--- and what a press delivers once it is bound.
--- ==============================================================================

local helpers = require("tests.helpers")
local Hotkeys = require("tests.support.platform.input_adapters_hotkeys")

local with_registrar = Hotkeys.with_registrar

local function nothing() end

helpers.describe("hotkey registrar: the chords it refuses", function()
	for _, case in ipairs({
		{ "Ctrl+A", "callback", "a callback that is no function" },
		{ "Ctrl+Shift", nothing, "a chord without a key" },
		{ nil, nothing, "no chord" },
		{ "Hyper+A", nothing, "an unknown modifier" },
		{ "Ctrl+RightShift", nothing, "a sided modifier as the key" },
		{ "Ctrl+Capslock", nothing, "Caps Lock as the key" },
	}) do
		helpers.it("refuses " .. case[3] .. " without reaching macOS and says so", function()
			with_registrar(function(registrar, native)
				local handle, refusal = registrar.bind(case[1], case[2])
				helpers.assert_nil(handle)
				helpers.assert_eq(refusal, registrar.OS_REFUSAL)
				helpers.assert_true(#refusal > 0, "the menu has a reason to show")
				helpers.assert_eq(#native.hotkeys, 0)
				helpers.assert_eq(registrar.live_count(), 0)
				helpers.assert_eq(native.logger.count("error"), 1)
			end)
		end)
	end

	helpers.it("binds Caps Lock with a modifier through its own entry only", function()
		with_registrar(function(registrar, native)
			helpers.assert_type(registrar.bind_capslock_chord("Ctrl+Capslock", nothing), "string")
			helpers.assert_eq({ native.hotkeys[1].mods, native.hotkeys[1].key }, { { "ctrl" }, "capslock" })
			helpers.assert_nil(registrar.bind_capslock_chord("Capslock", nothing), "a bare Caps Lock")
			helpers.assert_nil(registrar.bind_capslock_chord("Ctrl+RightShift", nothing), "another modifier")
			helpers.assert_eq(#native.hotkeys, 1)
		end)
	end)

	helpers.it("knows the modifier keys in any case, and nothing else", function()
		with_registrar(function(registrar)
			for _, name in ipairs({ "cmd", "rightcmd", "alt", "rightalt", "ctrl", "rightctrl", "shift", "rightshift",
				"fn", "capslock", "RightCmd", "CAPSLOCK" }) do
				helpers.assert_eq(registrar.key_is_modifier(name), true, name)
			end
			for _, other in ipairs({ "a", "space", "", 57, false }) do
				helpers.assert_eq(registrar.key_is_modifier(other), false, tostring(other))
			end
			helpers.assert_eq(registrar.key_is_modifier(nil), false)
		end)
	end)

	for name, refusal in pairs({
		raises = function() error("already registered") end,
		["answers nothing"] = function() return true, nil end,
		["answers false"] = function() return true, false end,
	}) do
		helpers.it("reports a hotkey macOS refuses when its bind " .. name .. ", then binds again", function()
			with_registrar(function(registrar, native)
				native.hooks.bind = refusal
				local handle, reason = registrar.bind("Ctrl+A", nothing)
				helpers.assert_nil(handle)
				helpers.assert_eq(reason, registrar.OS_REFUSAL)
				helpers.assert_eq(native.logger.count("warn"), 1)
				helpers.assert_eq(registrar.live_count(), 0)
				native.hooks.bind = nil
				helpers.assert_type(registrar.bind("Ctrl+A", nothing), "string", "the refusal left nothing locked")
			end)
		end)
	end
end)

helpers.describe("hotkey registrar: a key the layout lacks", function()
	helpers.it("refuses it, by name, only when the caller requires the layout", function()
		with_registrar(function(registrar, native)
			local handle, refusal = registrar.bind("Ctrl+G", nothing, { require_layout_key = true })
			helpers.assert_nil(handle)
			helpers.assert_contains(refusal, "'g'", "the reason names the key")
			helpers.assert_eq(#native.hotkeys, 0)
			for _, options in ipairs({ { require_layout_key = false }, {}, "require_layout_key" }) do
				local bound = registrar.bind("Ctrl+G", nothing, options)
				helpers.assert_type(bound, "string", "the US fallback is accepted otherwise")
				registrar.unbind(bound)
			end
		end)
	end)

	helpers.it("binds the keys the layout has, and the named keys of any layout", function()
		with_registrar(function(registrar)
			for _, chord in ipairs({ "Ctrl+A", "Ctrl+é", "Ctrl+Space", "Ctrl+F18" }) do
				helpers.assert_type(registrar.bind(chord, nothing, { require_layout_key = true }), "string", chord)
			end
			local handle, refusal = registrar.bind("Ctrl+Shift", nothing, { require_layout_key = true })
			helpers.assert_nil(handle)
			helpers.assert_eq(refusal, registrar.OS_REFUSAL, "a chord without a key has no layout reason")
		end)
	end)

	helpers.it("judges single characters alone", function()
		with_registrar(function(registrar)
			helpers.assert_nil(registrar.layout_key_refusal("a"))
			helpers.assert_nil(registrar.layout_key_refusal("A"), "whatever its case")
			helpers.assert_nil(registrar.layout_key_refusal("é"))
			helpers.assert_nil(registrar.layout_key_refusal("f19"), "a named key")
			helpers.assert_nil(registrar.layout_key_refusal(""))
			helpers.assert_nil(registrar.layout_key_refusal(nil))
			helpers.assert_nil(registrar.layout_key_refusal(5))
			helpers.assert_contains(registrar.layout_key_refusal("G"), "'g'")
			helpers.assert_contains(registrar.layout_key_refusal("ß"), "'ß'")
		end)
	end)
end)

helpers.describe("hotkey registrar: a press", function()
	helpers.it("reaches the callback with what macOS gave, and gives its answer back", function()
		with_registrar(function(registrar, native)
			local received
			registrar.bind("Ctrl+A", function(...) received = table.pack(...); return "done" end)
			helpers.assert_eq(native.press(1), "done")
			helpers.assert_eq(received.n, 0, "the port promises no argument")
			native.press(1, "repeat", nil)
			helpers.assert_eq({ received.n, received[1] }, { 2, "repeat" })
		end)
	end)

	helpers.it("contains and reports a callback that raises, and stays bound", function()
		with_registrar(function(registrar, native)
			local raises = true
			registrar.bind("Ctrl+A", function() if raises then error("action raised") end return "done" end)
			helpers.assert_nil(native.press(1))
			helpers.assert_eq(native.logger.count("error", "action raised"), 1)
			raises = false
			helpers.assert_eq(native.press(1), "done")
		end)
	end)

	helpers.it("is denied by any guard answer but true, and a raising guard is reported", function()
		with_registrar(function(registrar, native)
			local answer = "yes"
			registrar.bind("Ctrl+A", function() return "done" end)
			helpers.assert_eq(registrar.set_delivery_guard(function()
				if answer == "raise" then error("guard raised") end
				return answer
			end), true)
			helpers.assert_nil(native.press(1))
			helpers.assert_eq(native.logger.count("error"), 0)
			answer = "raise"
			helpers.assert_nil(native.press(1))
			helpers.assert_eq(native.logger.count("error", "guard raised"), 1)
			answer = true
			helpers.assert_eq(native.press(1), "done")
		end)
	end)

	helpers.it("keeps the guard in force when a new one is no function", function()
		with_registrar(function(registrar, native)
			registrar.set_delivery_guard(function() return false end)
			helpers.assert_eq(registrar.set_delivery_guard(true), false)
			helpers.assert_eq(native.logger.count("error"), 1)
			registrar.bind("Ctrl+A", function() return "done" end)
			helpers.assert_nil(native.press(1))
		end)
	end)

	helpers.it("is denied when its guard switched the hotkey off and on again", function()
		with_registrar(function(registrar, native)
			local handle = registrar.bind("Ctrl+A", function() return "done" end)
			registrar.set_delivery_guard(function()
				registrar.setEnabled(handle, false)
				registrar.setEnabled(handle, true)
				return true
			end)
			helpers.assert_nil(native.press(1), "the press belongs to the activation that ended")
			registrar.set_delivery_guard(function() return true end)
			helpers.assert_eq(native.press(1), "done")
		end)
	end)
end)

helpers.describe("hotkey registrar: its handles", function()
	helpers.it("counts and names every binding, and leaves one debug line per change", function()
		with_registrar(function(registrar, native)
			local function lines() return native.logger.count("debug") end
			local first = registrar.bind("shift+ctrl+a", nothing)
			helpers.assert_eq(lines(), 1, "a bind")
			local second = registrar.bind("Space", nothing)
			helpers.assert_true(first ~= second)
			helpers.assert_eq(registrar.live_count(), 2)
			helpers.assert_eq(registrar.chord_of(first), "Ctrl+Shift+A")
			helpers.assert_eq(registrar.chord_of(second), "Space")
			helpers.assert_eq(native.hotkeys[2].key, "space", "the spelling Hammerspoon resolves")
			helpers.assert_nil(registrar.chord_of("hotkey#0"))
			registrar.setEnabled(first, false)
			helpers.assert_eq(lines(), 3, "a suspension")
			registrar.unbind(first)
			helpers.assert_eq(lines(), 4, "a release")
			helpers.assert_eq(registrar.setEnabled(first, true), false)
			helpers.assert_eq(lines(), 5, "a suspension of nothing")
			helpers.assert_eq(registrar.unbind(first), false)
			helpers.assert_eq(lines(), 6, "a release of nothing")
			helpers.assert_eq(registrar.live_count(), 1)
			helpers.assert_eq(native.logger.count("error"), 0)
		end)
	end)

	helpers.it("asks macOS once for a state the hotkey already holds", function()
		with_registrar(function(registrar, native)
			local handle = registrar.bind("Ctrl+A", nothing)
			helpers.assert_eq(registrar.setEnabled(handle, true), true)
			helpers.assert_eq(native.hotkeys[1].calls, {}, "a bound hotkey is already enabled")
			registrar.setEnabled(handle, false)
			helpers.assert_eq(registrar.setEnabled(handle, nil), true, "no state means disabled")
			helpers.assert_eq(native.hotkeys[1].calls, { "disable" })
			helpers.assert_eq(registrar.setEnabled(handle, "on"), true, "any true value means enabled")
			helpers.assert_eq(native.hotkeys[1].calls, { "disable", "enable" })
		end)
	end)
end)

helpers.describe("hotkey registrar: a state macOS refuses", function()
	helpers.it("reports a state macOS refused, and asks again", function()
		for name, refusal in pairs({
			raises = function() error("hotkey gone") end, answers_nothing = nothing,
			answers_false = function() return false end,
		}) do
			with_registrar(function(registrar, native)
				local handle = registrar.bind("Ctrl+A", nothing)
				native.hooks.disable = refusal
				helpers.assert_eq(registrar.setEnabled(handle, false), false, name)
				helpers.assert_eq(native.logger.count("error"), 1, name)
				native.hooks.disable = nil
				helpers.assert_eq(registrar.setEnabled(handle, false), true, name)
				helpers.assert_eq(native.hotkeys[1].calls, { "disable", "disable" }, name)
			end)
		end
	end)

	helpers.it("refuses a state another change overtook", function()
		with_registrar(function(registrar, native)
			local handle = registrar.bind("Ctrl+A", nothing)
			registrar.setEnabled(handle, false)
			native.hooks.enable = function(hotkey)
				native.hooks.enable = nil
				hotkey.enabled = true
				registrar.setEnabled(handle, false)
				return hotkey
			end
			helpers.assert_eq(registrar.setEnabled(handle, true), false)
			helpers.assert_eq(registrar.has_live_binding({ "ctrl" }, Hotkeys.CODES.a), false)
		end)
	end)
end)

helpers.describe("hotkey registrar: a release macOS refuses", function()
	helpers.it("reports a hotkey that is neither deleted nor disabled, and deletes it later", function()
		for name, refusal in pairs({
			raises = function() error("disable raised") end, answers_nothing = nothing,
			answers_false = function() return false end,
		}) do
			with_registrar(function(registrar, native)
				local handle = registrar.bind("Ctrl+A", nothing)
				native.hooks.delete = function() error("delete raised") end
				native.hooks.disable = refusal
				helpers.assert_eq(registrar.unbind(handle), false, name)
				helpers.assert_eq(native.logger.count("error", "delete raised"), 1, name)
				helpers.assert_eq(native.logger.count("error", "disabled=false"), 1, name)
				helpers.assert_eq(registrar.release_pending(handle), false, "it is still registered")
				native.hooks = {}
				helpers.assert_eq(registrar.unbind(handle), true, name)
				helpers.assert_eq(registrar.live_count(), 0, name)
			end)
		end
	end)

	helpers.it("says when a hotkey that is not deleted is at least disabled", function()
		with_registrar(function(registrar, native)
			local handle = registrar.bind("Ctrl+A", nothing)
			native.hooks.delete = function() error("delete raised") end
			helpers.assert_eq(registrar.unbind(handle), false)
			helpers.assert_eq(native.logger.count("error", "disabled=true"), 1)
			helpers.assert_eq(native.logger.count("error", "disable error"), 0)
			helpers.assert_eq(native.press(1), "not delivered")
		end)
	end)
end)
