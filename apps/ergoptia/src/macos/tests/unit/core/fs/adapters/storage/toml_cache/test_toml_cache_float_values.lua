--- tests/unit/core/fs/adapters/storage/toml_cache/test_toml_cache_float_values.lua

--- ==============================================================================
--- MODULE: TOML Cache Float Values
--- DESCRIPTION:
--- A snapshot wrote 1.0 as `1`, so a warm start read back an integer where the
--- document holds a float: its text became "1" and integer division applied. A
--- value must come back as the parser gave it (toml-cache-float-kind).
--- ==============================================================================

local helpers = require("tests.helpers")
local Cache = require("tests.support.core.fs.toml_cache_files")

--- Stores a value, then reads it through a second instance, as a restart does.
local function restarted(value)
	local restored
	Cache.with(function(cache, source, start)
		if start == 2 then restored = cache.load(source.path); return end
		helpers.assert_eq(cache.store(source.path, value, cache.capture_source(source.path)), true)
	end, { restarts = 2 })
	return restored
end

helpers.describe("toml_cache float values (toml-cache-float-kind)", function()
	helpers.it("gives every number back with its kind and its text", function()
		local numbers = { 1.0, -2.0, 0.0, -0.0, 1e15, 1e16, 1e300, 0.1, 2.5e-10, 2 ^ 53, 1, -7, 0, math.maxinteger, math.huge, -math.huge }
		local restored = restarted({ numbers = numbers, nested = { ratio = 3.0 } })
		helpers.assert_type(restored, "table")
		for index, number in ipairs(numbers) do
			local back = restored.numbers[index]
			helpers.assert_eq({ math.type(back), tostring(back) }, { math.type(number), tostring(number) })
			helpers.assert_true(back == number)
		end
		helpers.assert_eq(math.type(restored.nested.ratio), "float")
	end)
end)

return true
