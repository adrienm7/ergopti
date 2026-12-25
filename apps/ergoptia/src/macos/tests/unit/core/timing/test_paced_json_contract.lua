--- tests/unit/core/timing/test_paced_json_contract.lua

--- ==============================================================================
--- MODULE: Paced JSON Exact Output
--- DESCRIPTION:
--- Pins the exact bytes of every scalar, container and key shape, the pause
--- cadence and the refusals of the pure-Lua encoder: the dashboard page parses
--- this text, so one wrong escape or number shows an empty dashboard.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.timing.engine.paced_json")

helpers.describe("paced_json: exact scalars", function()
	local cases = {
		{ true, "true" }, { false, "false" }, { 0, "0" }, { -7, "-7" }, { 12.0, "12" }, { -3.0, "-3" },
		{ 0.5, "0.5" }, { 0.1, "0.10000000000000001" }, { 2 ^ 53, "9007199254740992" },
		{ 1e300, "1.0000000000000001e+300" }, { -2 ^ 60, "-1.152921504606847e+18" },
		{ "", '""' }, { "a\"b\\c", '"a\\"b\\\\c"' }, { "\b\f\n\r\t", '"\\b\\f\\n\\r\\t"' },
		{ "\1\31\127", '"\\u0001\\u001f\\u007f"' }, { "é/", '"é/"' },
	}
	for index, case in ipairs(cases) do
		helpers.it("encodes scalar " .. index, function()
			helpers.assert_eq(Json.encode(case[1]), case[2])
		end)
	end
end)

helpers.describe("paced_json: containers and keys", function()
	local cases = {
		{ {}, "[]" }, { { 1 }, "[1]" }, { { 1, "a", false }, '[1,"a",false]' }, { { {}, { 2 } }, "[[],[2]]" },
		{ { a = 1 }, '{"a":1}' }, { { [5] = true }, '{"5":true}' }, { { [1.5] = {} }, '{"1.5":[]}' },
		{ { ["q\""] = "v" }, '{"q\\"":"v"}' },
	}
	for index, case in ipairs(cases) do
		helpers.it("encodes container " .. index, function()
			helpers.assert_eq(Json.encode(case[1]), case[2])
		end)
	end

	helpers.it("separates object members with one comma", function()
		local text = Json.encode({ a = 1, b = 2 })
		helpers.assert_true(text == '{"a":1,"b":2}' or text == '{"b":2,"a":1}', text)
	end)

	helpers.it("keeps every piece of a payload larger than one chunk", function()
		local list, expected = {}, {}
		for index = 1, 5000 do list[index], expected[index] = index, tostring(index) end
		helpers.assert_eq(Json.encode(list), "[" .. table.concat(expected, ",") .. "]")
	end)
end)

helpers.describe("paced_json: pauses and refusals", function()
	helpers.it("offers one pause every 512 values", function()
		for _, case in ipairs({ { 510, 0 }, { 511, 1 }, { 1022, 1 }, { 1023, 2 } }) do
			local list, pauses = {}, 0
			for index = 1, case[1] do list[index] = 0 end
			Json.encode(list, { pause = function() pauses = pauses + 1 end })
			helpers.assert_eq(pauses, case[2], case[1] .. " items plus the list")
		end
	end)

	local refused = {
		{ 0 / 0, "non-finite number" }, { math.huge, "non-finite number" }, { -math.huge, "non-finite number" },
		{ "\255", "string is not valid UTF-8" }, { { [true] = 1 }, "unsupported key type boolean" },
		{ function() end, "unsupported value type function" }, { nil, "unsupported value type nil" },
	}
	for index, case in ipairs(refused) do
		helpers.it("raises for refusal " .. index, function()
			local ok, err = pcall(Json.encode, case[1])
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "paced_json: " .. case[2])
		end)
	end
end)

helpers.describe("paced_json: number edges", function()
	helpers.it("keeps every digit of a large integer and writes minus zero as zero", function()
		helpers.assert_eq(Json.encode(9007199254740993), "9007199254740993")
		helpers.assert_eq(Json.encode(math.maxinteger), "9223372036854775807")
		helpers.assert_eq(Json.encode(-0.0), "0")
	end)
end)

return true
