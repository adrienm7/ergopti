--- tests/unit/platform/input/adapters/test_hotkey_registrar_grant.lua

--- ==============================================================================
--- MODULE: Hotkey Registrar Without the Permission
--- DESCRIPTION:
--- What a hotkey is while macOS does not trust the driver for Accessibility: off
--- for the user's keys, on for its owner, and live again with the grant.
--- ==============================================================================

local helpers = require("tests.helpers")
local Hotkeys = require("tests.support.platform.input_adapters_hotkeys")

local with_registrar = Hotkeys.with_registrar
local assert_eq = helpers.assert_eq
local A = Hotkeys.CODES.a

local function nothing() end

--- The answers macOS gives to a step it refuses.
local REFUSALS = {
	silent = function() return nil end,
	["false"] = function() return false end,
	raised = function() error("not trusted", 0) end,
}

helpers.describe("a hotkey bound without the permission", function()
	helpers.it("leaves its key alone until the grant, though its owner holds it", function()
		with_registrar(function(registrar, native)
			local runs = 0
			native.gate.close("test")
			registrar.bind("Ctrl+A", function() runs = runs + 1 end)
			assert_eq({ native.hotkeys[1].calls, native.hotkeys[1].enabled }, { { "disable" }, false })
			assert_eq(registrar.has_live_binding({ "ctrl" }, A), true)
			native.hotkeys[1].pressed()
			assert_eq(runs, 0, "a press macOS still delivers runs nothing")
			native.gate.open("test")
			assert_eq({ native.hotkeys[1].calls, native.hotkeys[1].enabled }, { { "disable", "enable" }, true })
			native.press(1)
			assert_eq(runs, 1)
			assert_eq(native.logger.count("error"), 0)
		end)
	end)

	helpers.it("stays live when its action needs no permission", function()
		with_registrar(function(registrar, native)
			native.gate.close("test")
			local free = registrar.bind("Ctrl+A", function() return "ran" end, { without_accessibility = true })
			registrar.bind("Ctrl+S", nothing, { without_accessibility = "yes" })
			assert_eq({ native.press(1), native.hotkeys[1].calls }, { "ran", {} })
			assert_eq(native.hotkeys[2].enabled, false, "only a plain yes counts")
			assert_eq({ registrar.setEnabled(free, false), registrar.setEnabled(free, true) }, { true, true })
			assert_eq(native.hotkeys[1].calls, { "disable", "enable" }, "its own switch still reaches macOS")
			native.gate.open("test")
			assert_eq(#native.hotkeys[1].calls, 2, "the grant is not its business")
		end)
	end)

	helpers.it("says so when macOS does not turn it off, and still comes back", function()
		for name, refusal in pairs(REFUSALS) do
			with_registrar(function(registrar, native)
				native.gate.close("test")
				native.hooks.disable = refusal
				local handle = registrar.bind("Ctrl+A", nothing)
				assert_eq(native.logger.count("error", registrar.chord_of(handle) .. " could not be turned off"), 1, name)
				native.hooks.disable = nil
				native.gate.open("test")
				assert_eq(native.hotkeys[1].calls, { "disable", "enable" }, name)
			end)
		end
	end)
end)

helpers.describe("a permission given back or taken away", function()
	helpers.it("turns off what is on, and nothing else", function()
		with_registrar(function(registrar, native)
			registrar.bind("Ctrl+A", nothing)
			local off = registrar.bind("Ctrl+S", nothing)
			registrar.setEnabled(off, false)
			native.gate.close("test")
			native.gate.open("test")
			assert_eq(native.hotkeys[1].calls, { "disable", "enable" })
			assert_eq(native.hotkeys[2].calls, { "disable" }, "its owner's own switch, once")
			native.gate.close("again")
			assert_eq(native.hotkeys[1].enabled, false)
		end)
	end)

	helpers.it("a hotkey switched meanwhile follows its owner", function()
		with_registrar(function(registrar, native)
			local first, second = registrar.bind("Ctrl+A", nothing), registrar.bind("Ctrl+S", nothing)
			native.gate.close("test")
			assert_eq({ registrar.setEnabled(first, false), registrar.setEnabled(second, false) }, { true, true })
			assert_eq(registrar.setEnabled(second, true), true)
			assert_eq(native.hotkeys[2].enabled, false, "macOS is asked for nothing it would refuse")
			native.gate.open("test")
			assert_eq({ native.hotkeys[1].enabled, native.hotkeys[2].enabled }, { false, true })
			assert_eq(native.hotkeys[2].calls[#native.hotkeys[2].calls], "enable")
		end)
	end)

	helpers.it("a hotkey macOS refuses at the grant is off, and can be switched on later", function()
		for name, refusal in pairs(REFUSALS) do
			with_registrar(function(registrar, native)
				native.gate.close("test")
				local handle = registrar.bind("Ctrl+A", nothing)
				native.hooks.enable = refusal
				native.gate.open("test")
				assert_eq(registrar.has_live_binding({ "ctrl" }, A), false, name)
				assert_eq(native.logger.count("error", registrar.chord_of(handle) .. " did not turn on"), 1, name)
				native.gate.close("again")
				assert_eq(native.hotkeys[1].calls, { "disable", "enable" }, name .. ": an off hotkey is not turned off")
				native.hooks.enable = nil
				native.gate.open("again")
				assert_eq(registrar.setEnabled(handle, true), true, name)
				assert_eq({ native.hotkeys[1].enabled, registrar.has_live_binding({ "ctrl" }, A) }, { true, true }, name)
			end)
		end
	end)

	helpers.it("a hotkey macOS refused is asked to turn off again before it is believed off", function()
		with_registrar(function(registrar, native)
			native.gate.close("test")
			local handle = registrar.bind("Ctrl+A", nothing)
			native.hooks.enable = REFUSALS.silent
			native.gate.open("test")
			assert_eq(registrar.setEnabled(handle, false), true)
			assert_eq(native.hotkeys[1].calls, { "disable", "enable", "disable" })
		end)
	end)

	helpers.it("a released hotkey is left alone", function()
		with_registrar(function(registrar, native)
			local handle = registrar.bind("Ctrl+A", nothing)
			registrar.unbind(handle)
			native.gate.close("test")
			native.gate.open("test")
			assert_eq(native.hotkeys[1].calls, { "delete" })
		end)
	end)

	helpers.it("the guard is not asked about a press nobody may have", function()
		with_registrar(function(registrar, native)
			local questions = 0
			registrar.set_delivery_guard(function() questions = questions + 1; return true end)
			registrar.bind("Ctrl+A", nothing)
			native.gate.close("test")
			native.hotkeys[1].pressed()
			assert_eq(questions, 0)
		end)
	end)
end)
