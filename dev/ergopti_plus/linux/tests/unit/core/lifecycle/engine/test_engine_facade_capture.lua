--- tests/unit/core/lifecycle/engine/test_engine_facade_capture.lua

--- ==============================================================================
--- MODULE: Facade Capture Contract
--- DESCRIPTION:
--- A captured facade stays current only while the same plain table is registered
--- under its name in the same package.loaded, with every captured function in
--- place, and no check ever runs something a replacement brought.
--- ==============================================================================

local helpers = require("tests.helpers")
local Capture = require("core.lifecycle.engine.facade_capture")

local NAME = "tests.engine_facade_capture.facade"

--- Registers a value under NAME for one callback, then removes it.
local function registered(value, callback)
	local previous = package.loaded[NAME]
	package.loaded[NAME] = value
	local ok, err = pcall(callback)
	package.loaded[NAME] = previous
	if not ok then error(err, 0) end
end

local function facade()
	return { first = function() end, second = function() end }
end

helpers.describe("facade capture (engine-facade-capture)", function()
	helpers.it("records the module, its name, its fields and each function", function()
		local module = facade()
		local fields = { "first", "second" }
		local captured = Capture.capture(NAME, module, fields)
		helpers.assert_true(rawequal(captured.modules, package.loaded))
		helpers.assert_eq(captured.module_name, NAME)
		helpers.assert_true(rawequal(captured.module, module))
		helpers.assert_true(rawequal(captured.fields, fields))
		helpers.assert_true(rawequal(captured.fns.first, module.first))
		helpers.assert_true(rawequal(captured.fns.second, module.second))
	end)

	helpers.it("reads fields raw, never through a metatable", function()
		local calls = 0
		local module = setmetatable({}, { __index = function() calls = calls + 1; return function() end end })
		local captured = Capture.capture(NAME, module, { "first" })
		helpers.assert_eq(calls, 0)
		helpers.assert_true(not captured.fns.first)
		local absent = Capture.capture(NAME, nil, { "first" })
		helpers.assert_eq(absent.fns.first, false, "a module that failed to load captures no function")
	end)

	helpers.it("stays current while nothing moved", function()
		local module = facade()
		registered(module, function()
			local captured = Capture.capture(NAME, module, { "first", "second" })
			helpers.assert_eq(Capture.current(captured), true)
		end)
	end)

	helpers.it("withdraws when any one function is replaced", function()
		for _, field in ipairs({ "first", "second" }) do
			local module = facade()
			registered(module, function()
				local captured = Capture.capture(NAME, module, { "first", "second" })
				module[field] = function() end
				helpers.assert_eq(Capture.current(captured), false, field)
			end)
		end
	end)
end)

helpers.describe("facade capture withdrawals (engine-facade-capture)", function()
	helpers.it("refuses a field that is absent or not a function, even unchanged", function()
		local module = { first = function() end, label = "text" }
		registered(module, function()
			helpers.assert_eq(Capture.current(Capture.capture(NAME, module, { "first", "gone" })), false)
			helpers.assert_eq(Capture.current(Capture.capture(NAME, module, { "label" })), false)
		end)
	end)

	helpers.it("refuses a non-table module even when registered under its name", function()
		registered(true, function()
			helpers.assert_eq(Capture.current(Capture.capture(NAME, true, {})), false)
		end)
		registered(nil, function()
			helpers.assert_eq(Capture.current(Capture.capture(NAME, nil, {})), false)
		end)
	end)

	helpers.it("refuses a facade that carries a metatable", function()
		local module = facade()
		registered(module, function()
			local captured = Capture.capture(NAME, module, { "first" })
			setmetatable(module, {})
			helpers.assert_eq(Capture.current(captured), false)
		end)
	end)

	helpers.it("refuses a module no longer registered under its name", function()
		local module = facade()
		registered(module, function()
			local captured = Capture.capture(NAME, module, { "first" })
			package.loaded[NAME] = facade()
			helpers.assert_eq(Capture.current(captured), false)
		end)
	end)

	helpers.it("refuses once package.loaded itself was swapped", function()
		local module = facade()
		registered(module, function()
			local captured = Capture.capture(NAME, module, { "first" })
			local original = package.loaded
			package.loaded = setmetatable({ [NAME] = module }, { __index = original })
			local ok, current = pcall(Capture.current, captured)
			package.loaded = original
			helpers.assert_true(ok, tostring(current))
			helpers.assert_eq(current, false)
		end)
	end)
end)
