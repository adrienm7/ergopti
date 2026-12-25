--- tests/unit/core/ui/tooltip/test_constant_keys_reader.lua

--- ==============================================================================
--- MODULE: Tooltip Constant Keys Reader (Linux)
--- DESCRIPTION:
--- The required-key accessor: values, refusals with their exact messages, the
--- caller's line in the error, and the arguments it refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keys = require("core.ui.engine.tooltip.constant_keys")

--- The message as written, with or without the position assert() prefixes.
local function assert_message(err, message)
	helpers.assert_eq((err:gsub("^.-:%d+: ", "")), message)
end

local function refused(fn)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, "must raise")
	return tostring(err)
end

helpers.describe("tooltip constant keys reader", function()
	local sections = { layout = { pad = 14, off = false } }

	helpers.it("reads the value of a section, false included", function()
		local read = Keys.reader(sections, "[owner]")
		helpers.assert_eq(read("layout", "pad"), 14)
		helpers.assert_eq(read("layout", "off"), false)
	end)

	helpers.it("calls a lazy source on every read", function()
		local calls = 0
		local read = Keys.reader(function()
			calls = calls + 1
			return { layout = { pad = calls } }
		end, "[owner]")
		helpers.assert_eq(calls, 0)
		helpers.assert_eq(read("layout", "pad"), 1)
		helpers.assert_eq(read("layout", "pad"), 2)
	end)

	helpers.it("names a missing section and a missing key with the owner's tag", function()
		local read = Keys.reader(sections, "[owner]")
		local err = refused(function() read("tint", "pad") end)
		helpers.assert_true(err:find(":%d+: %[owner%] missing section %[tint%] in the shared tooltip constants$") ~= nil, err)
		err = refused(function() read("layout", "gap") end)
		helpers.assert_true(err:find(":%d+: %[owner%] missing key %[layout%]%.gap in the shared tooltip constants$") ~= nil, err)
	end)

	helpers.it("treats a source that answers nothing or a scalar section as missing", function()
		for _, source in ipairs({ function() return nil end, function() return "text" end, { layout = "text" } }) do
			local err = refused(function() Keys.reader(source, "[owner]")("layout", "pad") end)
			helpers.assert_true(err:find("[owner] missing section [layout]", 1, true) ~= nil, err)
		end
	end)

	helpers.it("blames the line that asked for the value", function()
		local read = Keys.reader(sections, "[owner]")
		for _, ask in ipairs({ { "tint", "pad" }, { "layout", "gap" } }) do
			local line
			local function caller()
				line = debug.getinfo(1, "l").currentline + 1
				local value = read(ask[1], ask[2])
				return value
			end
			local function outer() local value = caller(); return value end
			local err = refused(outer)
			helpers.assert_true(err:find("test_constant_keys_reader.lua:" .. line .. ":", 1, true) ~= nil, err)
		end
	end)

	helpers.it("refuses a source or owner tag it cannot use", function()
		for _, source in ipairs({ false, "sections", 1 }) do
			local err = refused(function() Keys.reader(source, "[owner]") end)
			assert_message(err, "constant_keys.reader needs the sections")
		end
		helpers.assert_true(refused(function() Keys.reader(nil, "[owner]") end):find("needs the sections", 1, true) ~= nil)
		for _, owner in ipairs({ "", 3, {} }) do
			local err = refused(function() Keys.reader(sections, owner) end)
			assert_message(err, "constant_keys.reader needs its owner's tag")
		end
		helpers.assert_true(refused(function() Keys.reader(sections) end):find("owner's tag", 1, true) ~= nil)
	end)
end)
