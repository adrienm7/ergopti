--- tests/unit/platform/input/keyboard/test_connected_keyboards_registry.lua

--- ==============================================================================
--- MODULE: Connected Keyboards Registry Tests
--- DESCRIPTION:
--- Which registry entries are keyboards, in which order they are shown, and what
--- is asked of ioreg and logged when it does not answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")

local ADAPTER = "keyboard.adapters.connected_keyboards"
local RUNNER = "core.process.adapters.shell_runner"

local function device(product_id, name, changes)
	local row = { VendorID = 0x046d, ProductID = product_id, Product = name, PrimaryUsagePage = 1, PrimaryUsage = 6 }
	for field, value in pairs(changes or {}) do row[field] = value end
	return row
end

helpers.describe("connected keyboards: what is one (connected-keyboards-registry)", function()
	helpers.it("lists only a device whose usage is a keyboard's, by model or as the computer's own", function()
		World.with_adapter(ADAPTER, {}, function(Keyboards)
			local rows = {
				{ device(1, "Plain"), { id = "046d_0001", name = "Plain" } },
				{ device(1, "Other page", { PrimaryUsagePage = 12 }) },
				{ device(1, "Other usage", { PrimaryUsage = 2 }) },
				{ device(1, "Karabiner DriverKit VirtualHIDKeyboard") },
				{ device(1, "My Karabiner board") },
				{ device(0, "No identity", { VendorID = 0 }) },
				{ device(1, "Own", { ["Built-In"] = true }), { id = "built_in", name = "Own" } },
				{ device(1, "Plugged", { ["Built-In"] = false }), { id = "046d_0001", name = "Plugged" } },
				{ device(1, 42), { id = "046d_0001", name = "" } },
			}
			for index, row in ipairs(rows) do
				helpers.assert_eq(Keyboards.of({ row[1] }), { row[2] }, "device " .. index)
			end
			for _, unreadable in ipairs({ false, "text", 3 }) do helpers.assert_eq(Keyboards.of(unreadable), {}) end
			helpers.assert_eq(Keyboards.of(nil), {})
		end)
	end)

	helpers.it("orders them by name, then by model, and names a model once", function()
		World.with_adapter(ADAPTER, {}, function(Keyboards)
			helpers.assert_eq(Keyboards.of({
				device(5, "Beta"), device(9, "Alpha"), device(1, "Gamma"), device(4, "Beta"),
				device(6, "Beta"), device(9, "Renamed"), device(2, "Delta"), device(3, "Alpha"),
			}), {
				{ id = "046d_0003", name = "Alpha" }, { id = "046d_0009", name = "Alpha" },
				{ id = "046d_0004", name = "Beta" }, { id = "046d_0005", name = "Beta" },
				{ id = "046d_0006", name = "Beta" }, { id = "046d_0002", name = "Delta" },
				{ id = "046d_0001", name = "Gamma" },
			})
		end)
	end)

	helpers.it("orders many models of one name", function()
		World.with_adapter(ADAPTER, {}, function(Keyboards)
			local devices, expected = {}, {}
			-- 7 and 60 share no factor, so this visits every model once, out of order.
			for step = 0, 59 do devices[step + 1] = device(step * 7 % 60 + 1, "Keyboard") end
			for product_id = 1, 60 do
				expected[product_id] = { id = string.format("046d_%04x", product_id), name = "Keyboard" }
			end
			helpers.assert_eq(Keyboards.of(devices), expected)
		end)
	end)
end)

helpers.describe("connected keyboards: asking the registry (connected-keyboards-registry)", function()
	--- Lists the keyboards over an ioreg answering (ok, output) and a plist reader.
	local function list(ok, output, read)
		local calls, answers, decoded, lines = {}, {}, {}, nil
		World.with_adapter(ADAPTER, {
			hs = { plist = { readString = function(text) decoded[#decoded + 1] = text; return read(text) end } },
			modules = { [RUNNER] = { run = function(path, arguments, done)
				calls[#calls + 1] = { path, arguments }
				done(ok, output)
			end } },
		}, function(Keyboards, logger)
			Keyboards.list(function(keyboards) answers[#answers + 1] = keyboards end)
			lines = logger.lines
		end)
		helpers.assert_eq(calls, { { "/usr/sbin/ioreg", { "-r", "-c", "IOHIDDevice", "-d", "1", "-a" } } })
		return answers, lines, decoded
	end

	helpers.it("shows what the registry lists, without a warning", function()
		local answers, lines, decoded = list(true, "<plist/>", function() return { device(1, "Plain") } end)
		helpers.assert_eq(answers, { { { id = "046d_0001", name = "Plain" } } })
		helpers.assert_eq(lines, {})
		helpers.assert_eq(decoded, { "<plist/>" })
	end)

	helpers.it("warns and shows none when the registry gives nothing to read", function()
		local warning = { level = "warn", tag = "karabiner",
			text = "The connected keyboards could not be listed: only those of the file are shown." }
		local function devices() return { device(1, "Plain") } end
		local rows = {
			{ false, "<plist/>", devices, 0 }, { true, "", devices, 0 },
			{ true, "<plist/>", function() error("malformed") end, 1 },
			{ true, "<plist/>", function() return nil end, 1 }, { true, "<plist/>", function() return "text" end, 1 },
		}
		for index, row in ipairs(rows) do
			local answers, lines, decoded = list(row[1], row[2], row[3])
			helpers.assert_eq(answers, { {} }, "case " .. index)
			helpers.assert_eq(lines, { warning }, "case " .. index)
			helpers.assert_eq(#decoded, row[4], "case " .. index .. ": texts handed to the reader")
		end
	end)
end)

helpers.describe("the layout macOS uses now (connected-keyboards-registry)", function()
	helpers.it("answers its name and what each key types", function()
		local layout = { currentLayout = function() return "Ergopti" end, map = { [0] = "a", [36] = "return" } }
		World.with_adapter("keyboard.adapters.system_layout", { hs = { keycodes = layout } }, function(Layout)
			helpers.assert_eq(Layout.name(), "Ergopti")
			helpers.assert_eq(Layout.key(0), "a")
			helpers.assert_eq(Layout.key(36), "return")
			helpers.assert_nil(Layout.key(200))
		end)
	end)
end)
