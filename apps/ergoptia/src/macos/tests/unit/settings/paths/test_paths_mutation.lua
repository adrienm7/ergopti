--- tests/unit/settings/paths/test_paths_mutation.lua

--- ==============================================================================
--- MODULE: Config Paths, Derived Folders
--- DESCRIPTION:
--- Pins the folders derived from the configuration folder and names, and that a
--- refusal points at its caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.paths_mutation_fixture")
local with_paths = Fixture.with_paths
local APP = Fixture.APP
local SLUG = Fixture.SLUG
local FORMER_SLUG = Fixture.FORMER_SLUG
local DEFAULT_CONFIG = Fixture.DEFAULT_CONFIG

--- Asserts that a refusal names its caller, this file, before its message.
local function refused_at_caller(message, body)
	local ok, err = pcall(body)
	helpers.assert_eq(ok, false)
	helpers.assert_true(err:find("test_paths_mutation.lua:%d+: ") ~= nil, "caller position: " .. tostring(err))
	helpers.assert_eq(err:sub(-#message), message)
end





-- ==================================
-- ==================================
-- ======= 1/ Derived Folders =======
-- ==================================
-- ==================================

helpers.describe("config paths derived folders", function()
	helpers.it("recognizes every raw value that keeps the default folder", function()
		with_paths(nil, function(f)
			local home = "/Users/x"
			for value, expected in pairs({
				[""] = true, ["/Users/x/.config/" .. SLUG] = true, ["/Users/x/.config/" .. SLUG .. "/"] = true,
				["~/.config/" .. SLUG] = true, ["~/.config/" .. SLUG .. "/"] = true, ["~"] = false, ["/Users/x/.config"] = false,
				["/home/me/.config/" .. SLUG .. "/"] = false, [".config/" .. SLUG] = false, ["/a\0"] = false, [7] = false,
			}) do
				helpers.assert_eq(f.paths.config_override_is_default(value, home), expected, tostring(value))
			end
			helpers.assert_eq(f.paths.config_override_is_default(nil, home), true)
			helpers.assert_eq(f.paths.config_override_is_default("/Users/x/.config/" .. SLUG, "/Users/x//"), true)
			helpers.assert_eq(f.paths.config_override_is_default("~/.config/" .. SLUG, "x"), false)
		end)
	end)

	helpers.it("names the application folders", function()
		with_paths(nil, function(f)
			for name, expected in pairs({ [APP] = true, [FORMER_SLUG] = true, Documents = false }) do
				helpers.assert_eq(f.paths.is_app_folder_name(name), expected, name)
			end
		end)
	end)

	helpers.it("derives the metrics and cache folders, and refuses without a base", function()
		with_paths(nil, function(f)
			helpers.assert_eq(f.paths.metrics_dir("/data/cfg"), "/data/cfg/metrics")
			helpers.assert_eq(f.paths.metrics_dir("/data/cfg/"), "/data/cfg/metrics")
			helpers.assert_eq(f.paths.metrics_dir(), DEFAULT_CONFIG .. "metrics")
			for _, dir in ipairs({ "", 7 }) do
				refused_at_caller("config_paths.metrics_dir: a configuration directory is required", function()
					f.paths.metrics_dir(dir)
				end)
			end
			f.home = "/Users/x"
			helpers.assert_eq(f.paths.cache_dir(), "/Users/x/Library/Caches/" .. APP)
			helpers.assert_eq(f.paths.metrics_cache_dir(), "/Users/x/Library/Caches/" .. APP .. "/metrics")
			for _, home in ipairs({ "", "relative", false }) do
				f.home = home or nil
				refused_at_caller("config_paths.cache_dir: an absolute HOME is required", function() f.paths.cache_dir() end)
			end
		end)
	end)
end)
