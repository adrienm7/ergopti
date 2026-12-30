--- tests/unit/core/lifecycle/engine/test_engine_utf8_native.lua

--- ==============================================================================
--- MODULE: UTF-8 Shim Against Lua 5.4
--- DESCRIPTION:
--- This runner has Lua's own utf8 library, the semantics the LuaJIT shim
--- states it reimplements. Every lead byte with boundary continuation bytes is
--- judged by both; accepted strings must decode identically.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shim = require("core.lifecycle.engine.compat.utf8")
local native = assert(utf8, "this comparison needs the native utf8 library")

local SECOND = { 0x00, 0x7F, 0x80, 0x8F, 0x90, 0x9F, 0xA0, 0xBF, 0xC0, 0xFF }
local TAIL = { 0x7F, 0x80, 0xBF, 0xC0 }

local function each_string(callback)
	for lead = 0, 255 do
		local one = string.char(lead)
		callback(one)
		for _, b2 in ipairs(SECOND) do
			local two = one .. string.char(b2)
			callback(two)
			for _, b3 in ipairs(TAIL) do
				local three = two .. string.char(b3)
				callback(three)
				for _, b4 in ipairs(TAIL) do callback(three .. string.char(b4)) end
			end
		end
	end
end

helpers.describe("utf8 shim against Lua 5.4 (engine-utf8-native)", function()
	helpers.it("accepts, counts and decodes exactly what the native library does", function()
		local judged, mismatch = 0, nil
		each_string(function(s)
			judged = judged + 1
			if mismatch then return end
			local expected = native.len(s)
			local got = Shim.len(s)
			if (expected or false) ~= (got or false) then mismatch = { s, "len", expected, got }; return end
			if not expected then
				local raised = pcall(function() for _ in Shim.codes(s) do end end)
				if raised then mismatch = { s, "codes accepts ill-formed bytes" } end
				return
			end
			local want, have = {}, {}
			for p, c in native.codes(s) do want[#want + 1] = p .. ":" .. c end
			for p, c in Shim.codes(s) do have[#have + 1] = p .. ":" .. c end
			if table.concat(want, ",") ~= table.concat(have, ",") then mismatch = { s, "codes" }; return end
			local points = { native.codepoint(s, 1, -1) }
			if native.char(table.unpack(points)) ~= Shim.char(table.unpack(points)) then mismatch = { s, "char" } end
			if native.offset(s, expected + 1) ~= Shim.offset(s, expected + 1) then mismatch = { s, "offset past end" } end
			for index = 1, expected do
				if native.offset(s, index) ~= Shim.offset(s, index)
					or native.offset(s, -index) ~= Shim.offset(s, -index) then mismatch = { s, "offset" } end
			end
		end)
		helpers.assert_true(judged > 40000, "the corpus is exhaustive over lead bytes")
		helpers.assert_nil(mismatch and table.concat({ (mismatch[1]:gsub(".", function(c) return c:byte() .. " " end)),
			mismatch[2], tostring(mismatch[3]), tostring(mismatch[4]) }, " | "))
	end)

	helpers.it("keeps the native library when it is complete", function()
		helpers.assert_eq(Shim.install(), false)
		helpers.assert_true(rawequal(utf8, native))
	end)

	helpers.it("decodes a character range on a 5.4 host", function()
		helpers.assert_eq({ Shim.codepoint("abc", 2, 3) }, { 98, 99 })
	end)
end)
