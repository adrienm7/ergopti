--- tests/unit/core/logger/engine/sink/test_log_folders.lua

--- ==============================================================================
--- MODULE: Default Log Folder Tests
--- DESCRIPTION:
--- The early-boot logger writes to the folder this formula names before any
--- configuration is read, so the launcher, the logger and the support text must
--- all find the same ~/Library/Logs folder, one trailing slash and no double one.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppDirs = require("core.fs._generated.app_dirs")

helpers.describe("log_folders", function()
	helpers.it("names one folder per home, whatever the home's trailing slashes", function()
		helpers.with_fresh_modules({ "core.logger.engine.log_folders" }, function()
			local folders = require("core.logger.engine.log_folders")
			local expected = "/Users/zoe/" .. AppDirs.macos.relative .. "/"
			for _, home in ipairs({ "/Users/zoe", "/Users/zoe/", "/Users/zoe//" }) do
				local folder, extra = folders.default_logs_dir(home)
				helpers.assert_eq({ folder, extra }, { expected }, home)
			end
		end)
	end)

	helpers.it("answers nil without a home, and the shared temporary folder then", function()
		helpers.with_fresh_modules({ "core.logger.engine.log_folders" }, function()
			local folders = require("core.logger.engine.log_folders")
			helpers.assert_nil(folders.default_logs_dir(nil))
			helpers.assert_nil(folders.default_logs_dir(""))
			helpers.assert_nil(folders.default_logs_dir(5))
			helpers.assert_eq(folders.homeless_logs_dir(), "/tmp/" .. AppDirs.macos.folder_name .. "/")
		end)
	end)
end)

return true
