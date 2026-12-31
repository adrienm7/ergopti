--- tests/unit/platform/input/keyboard/test_source_selector.lua

--- ==============================================================================
--- MODULE: Native Input-source Selection Command Regression
--- DESCRIPTION:
--- Exercises the real bundle-bound helper resolver over controlled native file
--- identities. Selection identifiers remain argv data, and unavailable helpers
--- or invalid requests cannot authorize an alternate executable or AppleScript.
--- ==============================================================================

local helpers = require("tests.helpers")
local DRIVER_ROOT = "/Applications/Ergoptia.app/Contents/Resources/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"]
local EXECUTABLE = "/Applications/Ergoptia.app/Contents/MacOS/Ergoptia"


--- Runs the command builder with genuine helper resolution and native doubles.
--- @param options table Native file observation controls.
--- @param body function fn(selector, resolution_count).
local function with_fixture(options, body)
	helpers.with_stub_scope({ "layouts.adapters.input_source_selector", "keyboard.adapters.karabiner.lease_helper" }, function()
		local selector = helpers.load_with_stubs("layouts.adapters.input_source_selector", {
			fs = {
				symlinkAttributes = function(path)
					if path ~= EXECUTABLE then return nil end
					return { mode = "file", dev = 1, ino = options.inode or 2 }
				end,
				attributes = function(path)
					if path ~= EXECUTABLE then return nil end
					return { mode = "file", permissions = "rwxr-xr-x", dev = 1, ino = options.inode or 2 }
				end,
				pathToAbsolute = function(path) return path end,
			},
		})
		local helper = require("keyboard.adapters.karabiner.lease_helper")
		local resolve = helper.resolve
		local resolutions = 0
		helper.resolve = function()
			resolutions = resolutions + 1
			if options.resolution_raises then error("native helper observation failed") end
			return resolve(DRIVER_ROOT)
		end
		local original_getenv = os.getenv
		os.getenv = function(name)
			if name == "ERGOPTI_LAUNCHER_EXECUTABLE" then return EXECUTABLE end
			if name == "ERGOPTI_LAUNCHER_DEVICE" then return "1" end
			if name == "ERGOPTI_LAUNCHER_INODE" then return "2" end
			return original_getenv(name)
		end
		local ok, detail = xpcall(function()
			body(selector, function() return resolutions end)
		end, debug.traceback)
		os.getenv = original_getenv
		if not ok then error(detail, 0) end
	end)
end


helpers.describe("native input-source selection: exact command", function()
	helpers.it("resolves the real bundle identity and preserves the identifier as one literal argv", function()
		with_fixture({}, function(selector, resolutions)
			local identifier = 'com.ergopti."quoted".%s\\literal'
			local executable, args, environment, reason = selector.command(identifier)
			helpers.assert_eq(executable, EXECUTABLE)
			helpers.assert_eq(resolutions(), 1)
			helpers.assert_eq(#args, 2)
			helpers.assert_eq(args[1], "--select-input-source")
			helpers.assert_eq(args[2], identifier)
			helpers.assert_eq(environment.ERGOPTI_LAUNCHER_EXECUTABLE, EXECUTABLE)
			helpers.assert_eq(environment.ERGOPTI_LAUNCHER_DEVICE, "1")
			helpers.assert_eq(environment.ERGOPTI_LAUNCHER_INODE, "2")
			helpers.assert_nil(reason)
		end)
	end)

	helpers.it("refuses a changed native executable identity without a command", function()
		with_fixture({ inode = 3 }, function(selector)
			local executable, args, environment, reason = selector.command("com.apple.keylayout.US")
			helpers.assert_nil(executable)
			helpers.assert_nil(args)
			helpers.assert_nil(environment)
			helpers.assert_not_nil(reason)
		end)
	end)

	helpers.it("keeps localized names and exact candidates separate in native lookup argv", function()
		with_fixture({}, function(selector, resolutions)
			local executable, args, environment, reason = selector.command_named("French", "French")
			helpers.assert_eq(executable, EXECUTABLE)
			helpers.assert_eq(resolutions(), 1)
			helpers.assert_eq(#args, 3)
			helpers.assert_eq(args[1], "--select-input-source-by-name")
			helpers.assert_eq(args[2], "French")
			helpers.assert_eq(args[3], "French")
			helpers.assert_eq(environment.ERGOPTI_LAUNCHER_EXECUTABLE, EXECUTABLE)
			helpers.assert_nil(reason)
		end)
	end)

	helpers.it("rejects malformed named lookups before helper resolution", function()
		with_fixture({}, function(selector, resolutions)
			for _, case in ipairs({ { "", "id" }, { "French", "" }, { "bad\0name", "id" },
				{ "French", "bad\0id" }, { string.rep("é", 513), "id" }, { "French", {} } }) do
				local executable, args, environment, reason = selector.command_named(case[1], case[2])
				helpers.assert_nil(executable)
				helpers.assert_nil(args)
				helpers.assert_nil(environment)
				helpers.assert_eq(reason, "invalid_source")
			end
			helpers.assert_eq(resolutions(), 0)
		end)
	end)

	helpers.it("refuses malformed identifiers before native helper resolution", function()
		with_fixture({}, function(selector, resolutions)
			for _, case in ipairs({ {}, { value = "" }, { value = 7 }, { value = {} },
				{ value = "bad\0source" }, { value = string.rep("x", 1025) } }) do
				local executable, args, environment, reason = selector.command(case.value)
				helpers.assert_nil(executable)
				helpers.assert_nil(args)
				helpers.assert_nil(environment)
				helpers.assert_eq(reason, "invalid_source")
			end
			helpers.assert_eq(resolutions(), 0)
		end)
	end)

	helpers.it("reports helper resolution exceptions without choosing another executable", function()
		with_fixture({ resolution_raises = true }, function(selector)
			local executable, args, environment, reason = selector.command("com.apple.keylayout.US")
			helpers.assert_nil(executable)
			helpers.assert_nil(args)
			helpers.assert_nil(environment)
			helpers.assert_eq(reason, "helper_resolution_failed")
		end)
	end)

	helpers.it("copies every upgrade pair into one literal native argv transaction", function()
		with_fixture({}, function(selector, resolutions)
			local replacements = {
				{ old_id = "old1", new_id = "new1" },
				{ old_id = "old2", new_id = 'new2."literal"%s' },
			}
			local executable, args, environment, reason = selector.upgrade(replacements)
			replacements[1].new_id, replacements[2] = "changed", nil
			helpers.assert_eq(executable, EXECUTABLE)
			helpers.assert_eq(resolutions(), 1)
			helpers.assert_eq(#args, 5)
			helpers.assert_eq(args[1], "--upgrade-input-sources")
			helpers.assert_eq(args[2], "old1")
			helpers.assert_eq(args[3], "new1")
			helpers.assert_eq(args[4], "old2")
			helpers.assert_eq(args[5], 'new2."literal"%s')
			helpers.assert_eq(environment.ERGOPTI_LAUNCHER_EXECUTABLE, EXECUTABLE)
			helpers.assert_nil(reason)
		end)
	end)

	helpers.it("rejects malformed upgrade transactions before resolving or spawning a helper", function()
		with_fixture({}, function(selector, resolutions)
			for _, case in ipairs({ {}, { value = {} },
				{ value = { { old_id = "old", new_id = "" } } },
				{ value = { { old_id = "old", new_id = "bad\0new" } } },
				{ value = { { old_id = "old" }, { new_id = "new" } } },
				{ value = { [1] = { old_id = "old", new_id = "new" },
					[3] = { old_id = "old3", new_id = "new3" } } },
				{ value = { { old_id = "old", new_id = "new" }, foreign = true } } }) do
				local executable, args, environment, reason = selector.upgrade(case.value)
				helpers.assert_nil(executable)
				helpers.assert_nil(args)
				helpers.assert_nil(environment)
				helpers.assert_eq(reason, "invalid_entries")
			end
			helpers.assert_eq(resolutions(), 0)
		end)
	end)
end)
