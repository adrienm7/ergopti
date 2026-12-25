--- tests/unit/core/fs/adapters/storage/toml_cache/test_toml_cache_vanished_source.lua

--- ==============================================================================
--- MODULE: TOML Cache Vanished Source
--- DESCRIPTION:
--- A source deleted, or not yet readable, is a plain miss at each step: the
--- reader then parses for itself. A raise here would stop the hotstrings.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cache = require("tests.support.core.fs.toml_cache_files")

helpers.describe("toml_cache over a source that vanished", function()
	helpers.it("misses when the source was deleted after its snapshot", function()
		Cache.with(function(cache, source)
			helpers.assert_eq(cache.store(source.path, { "old" }, cache.capture_source(source.path)), true)
			helpers.assert_eq(cache.load(source.path), { "old" })
			source.attributes = function() return nil end
			helpers.assert_nil(cache.load(source.path))
			helpers.assert_eq({ cache.stats().hits, cache.stats().misses }, { 1, 1 })
		end)
	end)

	helpers.it("captures nothing when the first look at the source fails", function()
		Cache.with(function(cache, source)
			local native, looks = source.attributes, 0
			source.attributes = function(...)
				looks = looks + 1
				if looks > 1 then return native(...) end
			end
			helpers.assert_nil(cache.capture_source(source.path))
			helpers.assert_eq(looks, 1)
		end)
	end)

	helpers.it("answers nothing for a token it never issued", function()
		Cache.with(function(cache, source)
			local token = cache.capture_source(source.path)
			helpers.assert_eq(cache.read_snapshot(source.path, token), "[a]\n")
			for _, foreign in ipairs({ {}, "token", 5, false }) do
				helpers.assert_nil(cache.read_snapshot(source.path, foreign))
			end
			helpers.assert_nil(cache.read_snapshot(source.path, nil))
			helpers.assert_nil(cache.read_snapshot(nil, token))
		end)
	end)

	helpers.it("keeps an integer key past the exact range of a float", function()
		Cache.with(function(cache, source)
			local key = 9007199254740993
			helpers.assert_eq(cache.store(source.path, { [key] = "kept" }, cache.capture_source(source.path)), true)
			helpers.assert_eq(cache.load(source.path), { [key] = "kept" })
		end)
	end)
end)

return true
