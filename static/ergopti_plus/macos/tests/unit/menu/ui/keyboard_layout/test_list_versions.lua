--- tests/unit/menu/ui/keyboard_layout/test_list_versions.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Legacy Version Regression
--- DESCRIPTION:
--- An unversioned KeyboardLayout Name has no `_vX_Y_Z` suffix to read its
--- version from, which once printed "v? → v?" on the packaged app. The version
--- is traced to the installed bundle that ships the keylayout and read from its
--- Info.plist, and an unknown version is reported as nil instead of a
--- placeholder.
--- ==============================================================================

local helpers = require("tests.helpers")





-- ===============================================
-- ===============================================
-- ======= 1/ Legacy Layout Version Lookup =======
-- ===============================================
-- ===============================================

--- Loads layout_install with a fake keylayout listing and Info.plist store.
--- @param listing table Lines the `find` scan prints, per directory.
--- @param plists table Map { [Info.plist path] = content }.
--- @param callback function fn(install, reads) run with the fakes installed.
local function with_layout_fixture(listing, plists, callback)
	local saved_popen = io.popen
	local ok, err = xpcall(function()
		helpers.with_fresh_modules({
			"layouts.engine.registry.install",
			"core.fs.adapters.file_system",
			"core.fs.engine.dir",
		}, function()
			package.loaded["core.fs.engine.dir"] = { try_entries = function() return {}, false end }
			local reads = {}
			package.loaded["core.fs.adapters.file_system"] = {
				read_with_status = function(path)
					reads[#reads + 1] = path
					if plists[path] then return plists[path], "ok" end
					return nil, "absent", "no such file"
				end,
			}
			io.popen = function(command)
				local rows = {}
				for dir, lines in pairs(listing) do
					if command:find(dir, 1, true) then rows = lines end
				end
				local index = 0
				return {
					lines = function()
						return function()
							index = index + 1
							return rows[index]
						end
					end,
					close = function() return true end,
				}
			end
			local install = helpers.load_with_stubs("layouts.engine.registry.install")
			callback(install, reads)
		end)
	end, debug.traceback)
	io.popen = saved_popen
	if not ok then error(err, 0) end
end

local PLIST_210 = [[
<plist version="1.0"><dict>
	<key>CFBundleShortVersionString</key>
	<string>2.1.0</string>
</dict></plist>]]

helpers.describe("layout_install.layout_version", function()
	helpers.it("reads a versioned KeyboardLayout Name without touching the disk", function()
		with_layout_fixture({}, {}, function(install, reads)
			helpers.assert_eq(install.layout_version("Ergopti_v2_1_0_plus"), { 2, 1, 0 })
			helpers.assert_eq(#reads, 0)
		end)
	end)

	helpers.it("reads an unversioned layout's version from its bundle Info.plist", function()
		with_layout_fixture({
			["/Library/Keyboard Layouts"] = {
				"/Library/Keyboard Layouts/Ergopti.bundle/Contents/Resources/Ergopti_plus.keylayout",
			},
		}, {
			["/Library/Keyboard Layouts/Ergopti.bundle/Contents/Info.plist"] = PLIST_210,
		}, function(install)
			helpers.assert_eq(install.layout_version("Ergopti_plus"), { 2, 1, 0 })
		end)
	end)

	helpers.it("reports an unknown version when no installed bundle ships the layout", function()
		with_layout_fixture({}, {}, function(install)
			helpers.assert_nil(install.layout_version("Ergopti_plus"))
		end)
	end)

	helpers.it("reports an unknown version when the Info.plist declares none", function()
		with_layout_fixture({
			["/Library/Keyboard Layouts"] = {
				"/Library/Keyboard Layouts/Ergopti.bundle/Contents/Resources/Ergopti_plus.keylayout",
			},
		}, {
			["/Library/Keyboard Layouts/Ergopti.bundle/Contents/Info.plist"] = "<plist><dict></dict></plist>",
		}, function(install)
			helpers.assert_nil(install.layout_version("Ergopti_plus"))
		end)
	end)
end)
