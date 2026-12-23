--- tests/unit/platform/input/keyboard/test_hotkeys_wait_for_accessibility.lua

--- ==============================================================================
--- MODULE: Hotkeys Without the Accessibility Permission
--- DESCRIPTION:
--- macOS registers a hotkey without the permission, but the action behind it
--- types, copies or moves a window, which macOS refuses: the key was only
--- swallowed. These check that a hotkey leaves its key alone until the grant and
--- follows what its owner asked for meanwhile.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("hotkey_registrar: hotkeys wait for the Accessibility permission (boot-without-accessibility)", function()
	--- A registrar whose native hotkeys record whether macOS holds their key.
	--- @return table adapter, table gate, table natives In binding order.
	local function recorded()
		package.loaded["keyboard.adapters.event_tap_gate"] = nil
		local adapter, hs_stub = helpers.load_with_stubs("platform.input.hotkey_registrar"), _G.hs
		local natives = {}
		hs_stub.hotkey.bind = function(_, _, pressed)
			local native = { live = true, press = pressed }
			function native:enable() if self.refuses then return nil end; self.live = true; return self end
			function native:disable() self.live = false; return self end
			function native:delete() self.live = false end
			natives[#natives + 1] = native
			return native
		end
		return adapter, require("keyboard.adapters.event_tap_gate"), natives
	end

	helpers.it("a hotkey bound while waiting leaves its key to the application until the grant", function()
		local adapter, gate, natives = recorded()
		gate.close("test")
		local fired = 0
		local handle = adapter.bind("Ctrl+T", function() fired = fired + 1 end)
		helpers.assert_not_nil(handle, "a refusal by macOS must stay the only refusal")
		helpers.assert_eq(natives[1].live, false)
		natives[1].press()
		helpers.assert_eq(fired, 0)
		gate.open("test")
		helpers.assert_eq(natives[1].live, true)
		natives[1].press()
		helpers.assert_eq(fired, 1)
		gate.close("removed")
		helpers.assert_eq(natives[1].live, false)
	end)

	helpers.it("a hotkey switched off or on meanwhile follows its owner at the grant", function()
		local adapter, gate, natives = recorded()
		gate.close("test")
		local off, on = adapter.bind("Ctrl+T", function() end), adapter.bind("Ctrl+U", function() end)
		helpers.assert_eq(adapter.setEnabled(off, false), true)
		helpers.assert_eq(adapter.setEnabled(on, false), true)
		helpers.assert_eq(adapter.setEnabled(on, true), true)
		helpers.assert_eq(natives[2].live, false, "still waiting")
		gate.open("test")
		helpers.assert_eq(natives[1].live, false)
		helpers.assert_eq(natives[2].live, true)
	end)

	helpers.it("one that needs no permission stays live", function()
		local adapter, gate, natives = recorded()
		gate.close("test")
		adapter.bind("Cmd+Shift+R", function() end, { without_accessibility = true })
		helpers.assert_eq(natives[1].live, true)
	end)

	helpers.it("one macOS refuses at the grant reads as off, not as working", function()
		local adapter, gate, natives = recorded()
		gate.close("test")
		local handle = adapter.bind("Ctrl+T", function() end)
		natives[1].refuses = true
		gate.open("test")
		natives[1].refuses = false
		helpers.assert_eq(adapter.setEnabled(handle, true), true, "its owner can turn it on again")
		helpers.assert_eq(natives[1].live, true)
	end)
end)
