--- tests/unit/platform/input/adapters/test_hotkey_registrar_yielding.lua

--- ==============================================================================
--- MODULE: Hotkey Registrar Yielding
--- DESCRIPTION:
--- A conditional hotkey yields its key to a claim and comes back after it. These
--- cases refuse a native step, or change a hotkey from inside another's step, and
--- check that nobody gets back a hotkey they had switched off, nor loses one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Hotkeys = require("tests.support.platform.input_adapters_hotkeys")

local with_registrar = Hotkeys.with_registrar
local assert_eq = helpers.assert_eq
local A, S = Hotkeys.CODES.a, Hotkeys.CODES.s
local CLAIM = { { chord = "Cmd+A" } }

local function nothing() end

--- How often macOS was asked for one step of a hotkey.
local function asked(hotkey, step)
	local count = 0
	for _, name in ipairs(hotkey.calls) do if name == step then count = count + 1 end end
	return count
end

--- Runs a case with one conditional hotkey on Cmd+A.
--- @param body function Receives the registrar, the native side and the handle.
local function with_conditional(body)
	with_registrar(function(registrar, native)
		body(registrar, native, assert(registrar.bind_conditional({ "cmd" }, A, nothing)))
	end)
end

--- Switches the hotkey off while macOS refuses to follow.
local function switch_off_unheard(registrar, native, handle)
	native.hooks.disable = nothing
	assert_eq(registrar.setEnabled(handle, false), false, "macOS did not follow")
	native.hooks.disable = nil
end





-- ========================================
-- ========================================
-- ======= 1/ A Hotkey Switched Off =======
-- ========================================
-- ========================================

helpers.describe("a conditional hotkey its owner switched off", function()
	helpers.it("stays off after an ordinary hotkey took its key and gave it back", function()
		with_conditional(function(registrar, native, handle)
			switch_off_unheard(registrar, native, handle)
			local ordinary = registrar.bind("Cmd+A", nothing)
			assert_eq(asked(native.hotkeys[1], "disable"), 2, "macOS is asked again before the key is shared")
			assert_eq(registrar.unbind(ordinary), true)
			assert_eq({ native.hotkeys[1].enabled, registrar.has_live_binding({ "cmd" }, A) }, { false, false })
		end)
	end)

	helpers.it("stays off after a claim came and went, and macOS is asked again", function()
		with_conditional(function(registrar, native, handle)
			switch_off_unheard(registrar, native, handle)
			assert_eq(registrar.replace_physical_claims("unit", CLAIM), true)
			assert_eq(asked(native.hotkeys[1], "disable"), 2)
			assert_eq(registrar.replace_physical_claims("unit", {}), true)
			assert_eq({ native.hotkeys[1].enabled, registrar.has_live_binding({ "cmd" }, A) }, { false, false })
		end)
	end)

	helpers.it("stays off after a claim that macOS refused", function()
		with_conditional(function(registrar, native, handle)
			switch_off_unheard(registrar, native, handle)
			native.hooks.disable = nothing
			assert_eq(registrar.replace_physical_claims("unit", CLAIM), false)
			native.hooks.disable = nil
			assert_eq(registrar.replace_physical_claims("unit", {}), true)
			assert_eq(registrar.has_live_binding({ "cmd" }, A), false)
		end)
	end)

	helpers.it("stays off when it was switched off while a claim took its key", function()
		with_conditional(function(registrar, native, handle)
			native.hooks.disable = function(hotkey)
				native.hooks.disable = nil
				registrar.setEnabled(handle, false)
				hotkey.enabled = false
				return hotkey
			end
			assert_eq(registrar.replace_physical_claims("unit", CLAIM), false, "the claim was overtaken")
			assert_eq(registrar.has_live_binding({ "cmd" }, A), false)
			assert_eq(registrar.replace_physical_claims("unit", {}), true)
			assert_eq(registrar.has_live_binding({ "cmd" }, A), false)
		end)
	end)

	helpers.it("stays off when macOS refused it at the grant, though it had once made way", function()
		with_conditional(function(registrar, native)
			registrar.unbind(registrar.bind("Cmd+A", nothing))
			assert_eq(native.hotkeys[1].enabled, true, "back after the first ordinary hotkey")
			native.gate.close("test")
			native.hooks.enable = nothing
			native.gate.open("test")
			native.hooks.enable = nil
			registrar.unbind(registrar.bind("Cmd+A", nothing))
			assert_eq({ native.hotkeys[1].enabled, registrar.has_live_binding({ "cmd" }, A) }, { false, false })
		end)
	end)

	helpers.it("asks nobody whether it may run", function()
		with_registrar(function(registrar, native)
			local runs, questions = 0, 0
			local handle = registrar.bind("Cmd+A", function() runs = runs + 1 end)
			registrar.set_delivery_guard(function() questions = questions + 1; return true end)
			registrar.setEnabled(handle, false)
			native.hotkeys[1].pressed()
			assert_eq({ runs, questions }, { 0, 0 }, "a late press is dropped at once")
		end)
	end)

	helpers.it("is settled once macOS followed, and not asked for again", function()
		with_conditional(function(registrar, native, handle)
			switch_off_unheard(registrar, native, handle)
			assert_eq(registrar.setEnabled(handle, false), true)
			assert_eq(registrar.setEnabled(handle, false), true)
			assert_eq(asked(native.hotkeys[1], "disable"), 2, "the refused one and the accepted one")
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Refused Claims ========
-- ==================================
-- ==================================

helpers.describe("a claim macOS refuses", function()
	helpers.it("leaves the registrar free for another hotkey", function()
		with_conditional(function(registrar, native)
			native.hooks.disable = nothing
			assert_eq(registrar.bind("Cmd+A", nothing), nil, "the key was not given up")
			native.hooks.disable = nil
			assert_eq(registrar.has_live_binding({ "cmd" }, A), true, "its hotkey came back")
			helpers.assert_type(registrar.bind("Ctrl+S", nothing), "string")
		end)
	end)

	helpers.it("owes the hotkey it could not bring back", function()
		with_conditional(function(registrar, native)
			native.hooks.disable, native.hooks.enable = nothing, nothing
			assert_eq(registrar.replace_physical_claims("unit", CLAIM), false)
			assert_eq(registrar.has_live_binding({ "cmd" }, A), false)
			native.hooks.disable, native.hooks.enable = nil, nil
			assert_eq(registrar.replace_physical_claims("other", {}), true)
			assert_eq(registrar.has_live_binding({ "cmd" }, A), true, "the next change pays it")
		end)
	end)

	for name, case in pairs({
		["an untouched"] = { nil, true }, ["a requested"] = { true, true }, ["a switched-off"] = { false, false },
	}) do
		helpers.it("leaves " .. name .. " hotkey that yielded to another claim as it was", function()
			with_conditional(function(registrar, native)
				local neighbour = registrar.bind_conditional({ "ctrl" }, S, nothing)
				assert_eq(registrar.replace_physical_claims("first", { { chord = "Ctrl+S" } }), true)
				native.hooks.disable = function()
					if case[1] ~= nil then registrar.setEnabled(neighbour, case[1]) end
					return nil
				end
				assert_eq(registrar.replace_physical_claims("second", CLAIM), false)
				native.hooks.disable = nil
				assert_eq(registrar.has_live_binding({ "ctrl" }, S), false, "its key is still claimed")
				assert_eq(registrar.replace_physical_claims("first", {}), true)
				assert_eq(registrar.has_live_binding({ "ctrl" }, S), case[2])
			end)
		end)
	end

	helpers.it("touches neither an ordinary hotkey nor a free one", function()
		with_conditional(function(registrar, native)
			registrar.bind("Ctrl+S", nothing)
			assert_eq(registrar.replace_physical_claims("unit", { { chord = "Ctrl+S" }, { chord = "Cmd+Z" } }), true)
			assert_eq({ native.hotkeys[1].calls, native.hotkeys[2].calls }, { {}, {} })
			assert_eq(registrar.has_live_binding({ "ctrl" }, S), true)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Releasing a Hotkey =======
-- =====================================
-- =====================================

helpers.describe("a hotkey released while another change is under way", function()
	helpers.it("retries what an ordinary hotkey owes for that hotkey alone", function()
		with_conditional(function(registrar, native)
			local ordinary = registrar.bind("Cmd+A", nothing)
			native.hooks.enable = nothing
			assert_eq({ registrar.unbind(ordinary), registrar.release_pending(ordinary) }, { false, true })
			local before = asked(native.hotkeys[1], "enable")
			native.hooks.bind = function() return true, nil end
			assert_eq(registrar.bind_conditional({ "cmd" }, A, nothing), nil)
			assert_eq(asked(native.hotkeys[1], "enable"), before, "a refused hotkey pays no debt of others")
			native.hooks = {}
			assert_eq(registrar.unbind(ordinary), true)
			assert_eq(registrar.has_live_binding({ "cmd" }, A), true)
		end)
	end)

	for name, again in pairs({ ["released"] = false, ["released then switched off"] = true }) do
		helpers.it("does not come back when it was " .. name .. " while macOS enabled it", function()
			with_conditional(function(registrar, native, handle)
				registrar.setEnabled(handle, false)
				native.hooks.delete = function() error("busy", 0) end
				native.hooks.enable = function(hotkey)
					assert_eq(registrar.unbind(handle), false, "macOS keeps the hotkey")
					if again then registrar.setEnabled(handle, false) end
					return hotkey
				end
				assert_eq(registrar.setEnabled(handle, true), false, "the change was overtaken")
				assert_eq(registrar.has_live_binding({ "cmd" }, A), false)
			end)
		end)
	end

	helpers.it("reports why it could not be disabled, and only then", function()
		with_conditional(function(registrar, native, handle)
			native.hooks.delete = function() error("busy", 0) end
			registrar.unbind(handle)
			assert_eq(native.logger.count("error", "disable error"), 0, "it is at least disabled")
			native.hooks.disable = function() error("gone", 0) end
			registrar.unbind(handle)
			assert_eq(native.logger.count("error", "disable error=gone"), 1)
		end)
	end)

	helpers.it("names a hotkey bound by its key code after that key", function()
		with_conditional(function(registrar, _, handle)
			assert_eq(registrar.chord_of(handle), "native " .. registrar.physical_identity({ "cmd" }, A))
		end)
	end)
end)
