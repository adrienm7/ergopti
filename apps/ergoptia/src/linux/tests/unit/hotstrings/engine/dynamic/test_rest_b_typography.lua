--- tests/unit/hotstrings/engine/dynamic/test_rest_b_typography.lua

--- ==============================================================================
--- MODULE: Typography Layer File Handles (Linux)
--- DESCRIPTION:
--- Starting the typography layer reads the shared files and leaves none of them
--- open: the daemon lives as long as the session does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("settings.engine.paths")
local Files = require("tests.support.hotstrings.files")
local Settings = require("hotstrings.engine.dynamic.typography.typography_settings")

--- How many descriptors this process holds, counted with the collector stopped
--- so that a forgotten handle cannot be closed behind the count.
local function open_descriptors()
	local uv = require("luv")
	local handle, count = assert(uv.fs_scandir("/proc/self/fd")), 0
	while uv.fs_scandir_next(handle) do count = count + 1 end
	return count
end

helpers.describe("typography layer file handles", function()
	helpers.it("closes every shared file it read to start", function()
		local original, config = Paths.config, os.tmpname()
		Files.write(config, "[hotstrings.typography]\nactive = true\n")
		Paths.config = function() return config end
		Settings._reset_for_tests()
		collectgarbage("collect")
		collectgarbage("stop")
		local ok, failure = pcall(function()
			local before = open_descriptors()
			helpers.assert_eq(Settings.start(), true)
			helpers.assert_eq(open_descriptors(), before)
		end)
		collectgarbage("restart")
		Settings._reset_for_tests()
		Paths.config = original
		os.remove(config)
		if not ok then error(failure, 0) end
	end)
end)

return helpers
