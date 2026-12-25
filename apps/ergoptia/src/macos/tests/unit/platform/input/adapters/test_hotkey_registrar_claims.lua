--- tests/unit/platform/input/adapters/test_hotkey_registrar_claims.lua

--- ==============================================================================
--- MODULE: Hotkey Registrar Physical Claims
--- DESCRIPTION:
--- Who holds a physical key: the identity of a modifier set and a key code, the
--- explicit claims of each owner, the ordinary bindings, and the conditional ones,
--- which yield to both and come back when the last claim ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local Hotkeys = require("tests.support.platform.input_adapters_hotkeys")

local with_registrar = Hotkeys.with_registrar
local A, S = Hotkeys.CODES.a, Hotkeys.CODES.s

local function nothing() end

helpers.describe("physical identity", function()
	helpers.it("is one for every spelling of the same chord", function()
		with_registrar(function(registrar)
			local expected = "ctrl+shift:1"
			for _, case in ipairs({
				{ { "ctrl", "shift" }, S }, { { "shift", "ctrl" }, S }, { { "Shift", "Control" }, "s" },
				{ { "shift", "ctrl", "ctrl" }, "S" },
			}) do
				helpers.assert_eq(registrar.physical_identity(case[1], case[2]), expected)
			end
			helpers.assert_eq(registrar.physical_identity({}, S), ":1")
		end)
	end)

	helpers.it("exists for the key codes 0 to 127 alone", function()
		with_registrar(function(registrar)
			helpers.assert_type(registrar.physical_identity({}, 0), "string")
			helpers.assert_type(registrar.physical_identity({}, 127), "string")
			helpers.assert_type(registrar.physical_identity({}, "last"), "string")
			for _, key in ipairs({ -1, 128, 1.5, "past", "unknown", false }) do
				helpers.assert_nil(registrar.physical_identity({}, key), tostring(key))
			end
			helpers.assert_nil(registrar.physical_identity({ "hyper" }, 0), "an unknown modifier")
		end)
	end)
end)

helpers.describe("physical claims: the rows it refuses", function()
	for _, case in ipairs({
		{ "", {}, "owner", "an empty owner" },
		{ nil, {}, "owner", "no owner" },
		{ "unit", { { chord = "Ctrl+Shift" } }, "chord", "a chord without a key" },
		{ "unit", { { native_code = 0 } }, "native", "a key code without modifiers" },
		{ "unit", { { native_code = 0, mods = {}, chord = "A" } }, "native", "a key code and a chord" },
	}) do
		helpers.it("raises on " .. case[4] .. " and keeps the claims as they were", function()
			with_registrar(function(registrar)
				registrar.replace_physical_claims("unit", { { chord = "Ctrl+S", action = "kept" } })
				local before = registrar.physical_claims()
				local refusal = helpers.assert_throws(function()
					registrar.replace_physical_claims(case[1], case[2])
				end)
				helpers.assert_contains(tostring(refusal), case[3], "the refusal says what is wrong")
				helpers.assert_eq(registrar.physical_claims(), before)
				helpers.assert_eq(registrar.replace_physical_claims("unit", {}), true, "nothing stays locked")
			end)
		end)
	end
end)

helpers.describe("physical claims: what is claimed", function()
	helpers.it("lists the claims of every owner and the ordinary bindings, never a conditional one", function()
		with_registrar(function(registrar)
			registrar.replace_physical_claims("first", { { chord = "Ctrl+A", action = "copy", binding_id = "one" } })
			registrar.replace_physical_claims("second", {
				{ mods = { "shift" }, native_code = S, action = "none" }, { chord = "Ctrl+Unknownkey", action = "lost" },
			})
			local handle = registrar.bind("Space", nothing)
			registrar.bind_conditional({ "cmd" }, S, nothing)
			helpers.assert_eq(registrar.physical_claims(), {
				["ctrl:0"] = { action = "copy", binding_id = "one" },
				["shift:1"] = { action = "none" },
				[":49"] = { action = "explicit", binding_id = handle },
			})
			registrar.replace_physical_claims("first", {})
			registrar.unbind(handle)
			helpers.assert_eq(registrar.physical_claims(), { ["shift:1"] = { action = "none" } })
		end)
	end)

	helpers.it("sees a conflict with anything but the caller's own single assignment", function()
		with_registrar(function(registrar)
			local mods = { "ctrl" }
			local function conflict(owner, id) return registrar.has_physical_conflict(mods, A, owner, id) end
			helpers.assert_eq(conflict("unit", "one"), false, "a free key")
			registrar.replace_physical_claims("unit", { { chord = "Ctrl+A", binding_id = "one" } })
			helpers.assert_eq(conflict("unit", "one"), false, "its own assignment")
			helpers.assert_eq(conflict("unit", "two"), true, "another assignment of the owner")
			helpers.assert_eq(conflict("other", "one"), true, "the same name of another owner")
			helpers.assert_eq(registrar.has_physical_conflict({ "cmd" }, A, "other", "one"), false, "another chord")
			helpers.assert_eq(registrar.has_physical_conflict(mods, 128, "unit", "one"), true, "a key without identity")
		end)
	end)

	for _, case in ipairs({
		{ "one", "one", false, "the same assignment twice" }, { "one", "two", true, "two assignments" },
		{ nil, nil, true, "two assignments without a name" }, { "one", nil, true, "a second one without a name" },
	}) do
		helpers.it("counts " .. case[4] .. " as " .. (case[3] and "a conflict" or "one claim"), function()
			with_registrar(function(registrar)
				registrar.replace_physical_claims("unit", {
					{ chord = "Ctrl+A", binding_id = case[1], action = "first" },
					{ mods = { "ctrl" }, native_code = A, binding_id = case[2], action = "second" },
				})
				helpers.assert_eq(registrar.has_physical_conflict({ "ctrl" }, A, "unit", "one"), case[3])
				helpers.assert_eq(registrar.physical_claims()["ctrl:0"].action, "first", "the first row names the claim")
			end)
		end)
	end

	helpers.it("never lets an unnamed assignment exempt itself", function()
		with_registrar(function(registrar)
			registrar.replace_physical_claims("unit", { { chord = "Ctrl+A" } })
			helpers.assert_eq(registrar.has_physical_conflict({ "ctrl" }, A, "unit", nil), true)
		end)
	end)
end)

helpers.describe("physical claims: ordinary and live bindings", function()
	helpers.it("sees a conflict with an ordinary binding, not with a conditional one", function()
		with_registrar(function(registrar)
			registrar.bind_conditional({ "cmd" }, A, nothing)
			helpers.assert_eq(registrar.has_physical_conflict({ "cmd" }, A, "unit", "one"), false)
			local handle = registrar.bind("Ctrl+A", nothing)
			helpers.assert_eq(registrar.has_physical_conflict({ "ctrl" }, A, "unit", "one"), true)
			registrar.setEnabled(handle, false)
			helpers.assert_eq(registrar.has_physical_conflict({ "ctrl" }, A, "unit", "one"), true, "suspended, still held")
			registrar.unbind(handle)
			helpers.assert_eq(registrar.has_physical_conflict({ "ctrl" }, A, "unit", "one"), false)
		end)
	end)

	helpers.it("answers for a live binding only while it is enabled", function()
		with_registrar(function(registrar)
			helpers.assert_eq(registrar.has_live_binding({ "ctrl" }, A), false)
			local handle = registrar.bind("Ctrl+A", nothing)
			helpers.assert_eq(registrar.has_live_binding({ "ctrl" }, A), true)
			helpers.assert_eq(registrar.has_live_binding({ "ctrl" }, S), false, "another key")
			helpers.assert_eq(registrar.has_live_binding({ "cmd" }, A), false, "other modifiers")
			helpers.assert_eq(registrar.has_live_binding({ "ctrl" }, 128), false, "no key at all")
			registrar.setEnabled(handle, false)
			helpers.assert_eq(registrar.has_live_binding({ "ctrl" }, A), false)
			registrar.bind_conditional({ "cmd" }, S, nothing)
			helpers.assert_eq(registrar.has_live_binding({ "cmd" }, S), true, "a conditional binding answers too")
		end)
	end)

	helpers.it("binds a chord whose key has no code, and claims nothing for it", function()
		with_registrar(function(registrar, native)
			helpers.assert_type(registrar.bind("Ctrl+Unknownkey", nothing), "string")
			helpers.assert_eq(registrar.physical_claims(), {})
			helpers.assert_eq(native.hotkeys[1].key, "unknownkey")
			helpers.assert_eq(registrar.has_live_binding({}, 128), false)
		end)
	end)
end)

helpers.describe("conditional bindings", function()
	helpers.it("bind a key code, whatever the layout puts on it", function()
		with_registrar(function(registrar, native)
			local handle = registrar.bind_conditional({ "shift", "ctrl" }, S, function() return "done" end)
			helpers.assert_eq({ native.hotkeys[1].mods, native.hotkeys[1].key }, { { "ctrl", "shift" }, S })
			helpers.assert_contains(registrar.chord_of(handle), "ctrl+shift:1", "the label names the key code")
			helpers.assert_eq(native.press(1), "done")
			for _, code in ipairs({ "s", 128, -1 }) do
				helpers.assert_nil(registrar.bind_conditional({}, code, nothing), tostring(code))
			end
			helpers.assert_nil(registrar.bind_conditional({ "hyper" }, S, nothing))
			helpers.assert_eq(#native.hotkeys, 1)
		end)
	end)

	helpers.it("are refused on a claimed key and allowed beside it", function()
		with_registrar(function(registrar, native)
			registrar.replace_physical_claims("unit", { { chord = "Ctrl+A" } })
			registrar.bind("Ctrl+S", nothing)
			helpers.assert_nil(registrar.bind_conditional({ "ctrl" }, A, nothing), "an explicit claim")
			helpers.assert_nil(registrar.bind_conditional({ "ctrl" }, S, nothing), "an ordinary binding")
			helpers.assert_type(registrar.bind_conditional({ "cmd" }, A, nothing), "string")
			helpers.assert_eq(#native.hotkeys, 2)
		end)
	end)

	helpers.it("cannot be enabled while their key is claimed, and come back after", function()
		with_registrar(function(registrar, native)
			local handle = registrar.bind_conditional({ "ctrl" }, A, function() return "done" end)
			registrar.replace_physical_claims("unit", { { chord = "Ctrl+A" } })
			helpers.assert_eq(native.press(1), "not delivered")
			helpers.assert_eq(registrar.setEnabled(handle, true), false)
			helpers.assert_eq(native.hotkeys[1].enabled, false)
			registrar.replace_physical_claims("unit", {})
			helpers.assert_eq(native.press(1), "done")
		end)
	end)

	helpers.it("leave the bindings of other keys alone when they yield and return", function()
		with_registrar(function(registrar, native)
			registrar.bind_conditional({ "ctrl" }, A, nothing)
			registrar.bind_conditional({ "ctrl" }, S, nothing)
			local ordinary = registrar.bind("Ctrl+A", nothing)
			helpers.assert_eq({ native.hotkeys[1].enabled, native.hotkeys[2].enabled }, { false, true })
			helpers.assert_eq(registrar.release_pending(ordinary), false)
			registrar.unbind(ordinary)
			helpers.assert_eq({ native.hotkeys[1].enabled, native.hotkeys[2].enabled }, { true, true })
			helpers.assert_eq(native.hotkeys[2].calls, {}, "the other key was never touched")
			helpers.assert_eq(registrar.release_pending(ordinary), false, "a released handle is unknown")
		end)
	end)
end)

helpers.describe("physical claims: a change inside a change", function()
	--- Runs an action while the registrar switches a conditional binding off.
	local function during_a_change(action)
		with_registrar(function(registrar, native)
			registrar.bind_conditional({ "ctrl" }, A, nothing)
			local seen
			native.hooks.disable = function(hotkey)
				native.hooks.disable = nil
				hotkey.enabled = false
				seen = table.pack(action(registrar))
				return hotkey
			end
			helpers.assert_eq(registrar.replace_physical_claims("unit", { { chord = "Ctrl+A" } }), true)
			helpers.assert_eq(seen[1] or false, false, "the inner change is refused")
			helpers.assert_eq(registrar.live_count(), 1)
			helpers.assert_eq(#native.hotkeys, 1)
			helpers.assert_type(registrar.bind("Ctrl+S", nothing), "string", "changes are open again")
		end)
	end

	helpers.it("refuses other claims and other bindings", function()
		during_a_change(function(registrar) return registrar.replace_physical_claims("other", { { chord = "Ctrl+S" } }) end)
		during_a_change(function(registrar) return registrar.bind("Ctrl+S", nothing) end)
		during_a_change(function(registrar) return registrar.bind_conditional({ "ctrl" }, S, nothing) end)
	end)
end)
