--- tests/unit/core/fs/adapters/storage/toml_cache/test_toml_cache_float_values.lua

--- ==============================================================================
--- MODULE: TOML Cache Float Values
--- DESCRIPTION:
--- A snapshot wrote 1.0 as `1`, so a warm start read back an integer where the
--- document holds a float: its text became "1" and integer division applied. A
--- value must come back as the parser gave it (toml-cache-float-kind).
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.fs.adapters.toml_cache"
local SOURCE = os.tmpname() .. ".toml"

--- Stores a value, then reads it through a second instance, as a restart does.
local function restarted(value)
	local lfs = require("lfs")
	local dir = os.tmpname()
	assert(os.remove(dir))
	assert(lfs.mkdir(dir))
	local previous = rawget(_G, "hs")
	local restored
	local ok, err = xpcall(function()
		local file = assert(io.open(SOURCE, "wb"))
		file:write("[a]\n")
		file:close()
		for _, start in ipairs({ "cold", "warm" }) do
			helpers.with_fresh_modules({ MODULE, "core.logger.engine.logger" }, function()
				package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
				_G.hs = { fs = { attributes = lfs.attributes, mkdir = lfs.mkdir } }
				local cache = require(MODULE)
				cache.init(dir)
				local token = cache.capture_source(SOURCE)
				if start == "warm" then restored = cache.load(SOURCE); return end
				helpers.assert_eq(cache.store(SOURCE, value, token), true)
			end)
		end
	end, debug.traceback)
	_G.hs = previous
	for name in lfs.dir(dir) do if name ~= "." and name ~= ".." then os.remove(dir .. "/" .. name) end end
	lfs.rmdir(dir)
	os.remove(SOURCE)
	if not ok then error(err, 0) end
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
