--- tests/unit/keyboard/engine/config/test_connected_keyboards.lua

--- ==============================================================================
--- MODULE: Connected Keyboards Test (macOS)
--- DESCRIPTION:
--- Which devices of the I/O Registry are keyboards the user can set apart, and
--- the names tap_hold.toml gives them.
--- ==============================================================================

local helpers = require("tests.helpers")

local function device(vendor, product, name, extra)
	local row = { VendorID = vendor, ProductID = product, Product = name, PrimaryUsagePage = 1, PrimaryUsage = 6 }
	for field, value in pairs(extra or {}) do row[field] = value end
	return row
end

helpers.describe("the keyboards connected to a Mac (keyboards-connected)", function()
	helpers.it("names each model once, the computer's own apart, and no virtual one", function()
		local listed = helpers.load_with_stubs("keyboard.engine.runtime.connected_keyboards").of({
			device(0x046d, 0xc31c, "USB Keyboard"), device(0x046d, 0xc31c, "USB Keyboard"),
			device(0x05ac, 0x0342, "Apple Internal Keyboard / Trackpad", { ["Built-In"] = true }),
			device(0x16c0, 0x27db, "Karabiner DriverKit VirtualHIDKeyboard 1.8.0"),
			device(0x046d, 0xc077, "USB Mouse", { PrimaryUsage = 2 }), device(0x1234, 0x0001, "Volume knob", { PrimaryUsagePage = 12, PrimaryUsage = 1 }),
			{},
		})
		helpers.assert_eq(listed, { { id = "built_in", name = "Apple Internal Keyboard / Trackpad" }, { id = "046d_c31c", name = "USB Keyboard" } })
	end)

	helpers.it("answers an empty list when the registry cannot be read", function()
		local List = helpers.load_with_stubs("keyboard.engine.runtime.connected_keyboards")
		local runner = package.loaded["core.process.adapters.shell_runner"]
		package.loaded["core.process.adapters.shell_runner"] = { run = function(path, args, done)
			helpers.assert_eq(path, "/usr/sbin/ioreg")
			helpers.assert_eq(args[#args], "-a")
			done(false, nil)
		end }
		local answers = {}
		local ok, detail = pcall(List.list, function(keyboards) answers[#answers + 1] = keyboards end)
		package.loaded["core.process.adapters.shell_runner"] = runner
		if not ok then error(detail, 0) end
		helpers.assert_eq(answers, { {} })
	end)
end)
