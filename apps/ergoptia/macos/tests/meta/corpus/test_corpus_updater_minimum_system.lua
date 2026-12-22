--- tests/meta/corpus/test_corpus_updater_minimum_system.lua

--- ==============================================================================
--- MODULE: Updater Minimum System (macOS)
--- DESCRIPTION:
--- Replays the shared contract of the minimum system a release states, then how
--- this driver reads the version of its own system.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("updater minimum system (macOS)", function()
	require("tests.lua.minimum_system_contract")(helpers)

	helpers.it("the running macOS is read from the host, and an unreadable one refuses nothing", function()
		local Updater = require("updater.engine")
		local host = require("hs").host
		local real = host.operatingSystemVersion
		host.operatingSystemVersion = function() return { major = 11, minor = 7, patch = 10 } end
		local old = Updater.system_refusal("Minimum system: macOS 12.3")
		host.operatingSystemVersion = function() return { major = 12, minor = 3, patch = 0 } end
		local reached = Updater.system_refusal("Minimum system: macOS 12.3")
		host.operatingSystemVersion = function() error("no host") end
		local unknown = Updater.system_refusal("Minimum system: macOS 12.3")
		host.operatingSystemVersion = real
		helpers.assert_eq(old and old.current, "11.7.10")
		helpers.assert_nil(reached)
		helpers.assert_nil(unknown)
	end)
end)
