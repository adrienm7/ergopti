--- tests/unit/settings/migration/test_registry_cache_unknown_failure.lua

--- ==============================================================================
--- MODULE: Registry Cache, A Failure Of Unknown Shape
--- DESCRIPTION:
--- Only a cache that says it is stale is reported as stale. Any other failure
--- while it is opened, whatever value it carries, is reported as a refused
--- cache, and the authoritative registry is parsed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.registry_cache_fixture")

helpers.describe("registry cache: a failure that names no staleness", function()
	helpers.it("refuses the cache and parses the registry when the hash port raises a table", function()
		Fixture.with_cache(function(f)
			Fixture.memory_ports(f)
			helpers.assert_eq(f.load().issued, 1)
			local native_hash, raised = f.ports.hash, false
			f.cache._reset()
			f.ports.hash = function(bytes)
				if bytes == Fixture.PAYLOAD and not raised then
					raised = true
					error({ code = 1 })
				end
				return native_hash(bytes)
			end
			f.cache.init({ cache_path = Fixture.CACHE, ports = f.ports })
			helpers.assert_eq(f.load().model, { answer = 42 })
			helpers.assert_contains(f.lines[1], "warn " .. Fixture.TAG .. "parse cache refused: table")
		end)
	end)
end)
