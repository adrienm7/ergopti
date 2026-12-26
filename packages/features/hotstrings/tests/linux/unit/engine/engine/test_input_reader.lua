--- tests/unit/hotstrings/engine/engine/test_input_reader.lua

--- ==============================================================================
--- MODULE: Characters of the keycodes (Linux)
--- DESCRIPTION:
--- Reads the character a keycode gives on the shared layout tables, plain and
--- shifted, and the refusal to start without those tables: a driver with no
--- keycode data would type nothing and say nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Reader = require("hotstrings.engine.input_reader")

local KEY_ESC, KEY_Q, KEY_A = 1, 16, 30

--- Loads a private reader with one of its dependencies replaced, and reports
--- what it logged.
local function load_with(dependency_name, dependency)
	local logs = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "error" }) do
		logger[level] = function(_, format, ...) logs[#logs + 1] = level .. " " .. format:format(...) end
	end
	local previous = package.loaded["core.logger.engine.shim"]
	package.loaded["core.logger.engine.shim"] = logger
	local own = package.loaded["hotstrings.engine.input_reader"]
	local ok, result = pcall(helpers.load_module_with_dependency,
		"hotstrings.engine.input_reader", dependency_name, dependency)
	package.loaded["core.logger.engine.shim"] = previous
	package.loaded["hotstrings.engine.input_reader"] = own
	return ok, tostring(result), table.concat(logs, "\n")
end

helpers.describe("the character of a keycode (linux-input-reader)", function()
	helpers.it("reads plain and shifted keys on each layout", function()
		helpers.assert_eq(Reader.resolve_char(KEY_A, "qwerty", false), "a")
		helpers.assert_eq(Reader.resolve_char(KEY_A, "qwerty", true), "A")
		helpers.assert_eq(Reader.resolve_char(KEY_Q, "azerty", false), "a")
		helpers.assert_eq(Reader.resolve_char(KEY_Q, "qwerty", false), "q")
	end)

	helpers.it("falls back to qwerty for a layout it has no table of", function()
		helpers.assert_eq(Reader.resolve_char(KEY_Q, "bepo", false), "q")
		helpers.assert_eq(Reader.resolve_char(KEY_Q, "bepo", true), "Q")
	end)

	helpers.it("gives nothing for a key that prints nothing", function()
		helpers.assert_nil(Reader.resolve_char(KEY_ESC, "qwerty", false))
		helpers.assert_nil(Reader.resolve_char(KEY_ESC, "qwerty", true))
	end)

	helpers.it("hands the loaded tables to the other owners", function()
		local layouts = Reader.get_layouts()
		helpers.assert_eq(layouts.qwerty.unshifted[KEY_A], "a")
		helpers.assert_eq(layouts.azerty.unshifted[KEY_Q], "a")
	end)

	helpers.it("says when the tables are read, and refuses to load without them", function()
		local ok, _, logs = load_with("core.logger.engine.unused", {})
		helpers.assert_true(ok)
		helpers.assert_contains(logs, "info evdev keycode tables loaded")
		for name, broken in pairs({
			["platform.input.keycodes.evdev"] = false,
			["core.text.engine.json"] = {},
		}) do
			local loaded, problem, said = load_with(name, broken)
			helpers.assert_true(not loaded, name .. " missing must stop the load")
			helpers.assert_contains(problem, "single source", name)
			helpers.assert_contains(said, "error shared evdev load failed", name)
		end
		local _, _, said = load_with("platform.input.keycodes.evdev", {})
		helpers.assert_contains(said, "platform.input.keycodes.evdev module unavailable")
		_, _, said = load_with("core.text.engine.json", false)
		helpers.assert_contains(said, "no JSON decoder available")
	end)

	helpers.it("names why the loader itself failed", function()
		local _, _, said = load_with("platform.input.keycodes.evdev",
			{ load = function() return nil, "the file is torn" end })
		helpers.assert_contains(said, "the file is torn")
		_, _, said = load_with("platform.input.keycodes.evdev", { load = function() return nil end })
		helpers.assert_contains(said, "(unknown)")
	end)
end)
