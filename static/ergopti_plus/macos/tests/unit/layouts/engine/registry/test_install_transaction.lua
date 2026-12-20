--- tests/unit/layouts/engine/registry/test_install_transaction.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Bundle Discovery Regression
--- DESCRIPTION:
--- The installed-bundle probes read fresh layout resources, never cache a
--- failed or partial listing, prove a missing folder before listing it, and
--- report a bundle both Keyboard Layouts folders hold. Installing a bundle is
--- the layout manager window's job, so no install transaction is left here.
--- ==============================================================================

local helpers = require("tests.helpers")


--- Lists `name` in the user folder; the system folder is empty unless
--- `in_system` says the same bundle is there too.
--- @param name string Bundle basename the user folder holds.
--- @param callback function Runs with the fake listings installed.
--- @param in_system boolean|nil Whether the system folder holds it too.
local function with_fake_bundle_listing(name, callback, in_system)
	local original_popen = io.popen
	local original_dir = package.loaded["core.fs.engine.dir"]
	local original_fs = package.loaded["core.fs.adapters.file_system"]
	package.loaded["core.fs.adapters.file_system"] = setmetatable({
		classify_no_follow = function() return { mode = "directory" }, "ok" end,
	}, { __index = original_fs or {} })
	package.loaded["core.fs.engine.dir"] = { try_entries = function(dir)
		local system_scan = dir:sub(1, 1) == "/" and dir:find("/Library/Keyboard Layouts", 1, true) == 1
		if system_scan and in_system ~= true then return {}, true end
		return { name }, true
	end }
	io.popen = function() error("a native listing must not fall back to a directory-listing process") end
	local ok, err = xpcall(callback, debug.traceback)
	io.popen = original_popen
	package.loaded["core.fs.engine.dir"] = original_dir
	package.loaded["core.fs.adapters.file_system"] = original_fs
	if not ok then error(err, 0) end
end

helpers.describe("layout_install: bundles installed in both scopes", function()
	helpers.it("lists a bundle the user and the system folders both hold", function()
		with_fake_bundle_listing("Ergopti_v1.0.0.bundle", function()
			local install = helpers.load_with_stubs("layouts.engine.registry.install", {
				fs = { attributes = function() return { mode = "file" } end },
			})
			helpers.assert_eq(install.duplicate_bundles(), { "Ergopti_v1.0.0.bundle" },
				"the listing sees the bundle in both folders")
		end, true)
	end)

	helpers.it("lists nothing while only the user folder holds the bundle", function()
		with_fake_bundle_listing("Ergopti_v1.0.0.bundle", function()
			local install = helpers.load_with_stubs("layouts.engine.registry.install", {
				fs = { attributes = function() return { mode = "file" } end },
			})
			helpers.assert_eq(install.duplicate_bundles(), {})
		end)
	end)
end)

helpers.describe("layout_install: fresh bundle resources", function()
	helpers.it("sees added and removed layouts without launching a directory scan", function()
		local layouts = { "first.keylayout" }
		local original_popen = io.popen
		local original_fs, original_dir = package.loaded["core.fs.adapters.file_system"], package.loaded["core.fs.engine.dir"]
		package.loaded["core.fs.adapters.file_system"], package.loaded["core.fs.engine.dir"] = nil, nil
		local ok, err = xpcall(function()
			io.popen = function() error("native enumeration must not spawn find") end
			local install = helpers.load_with_stubs("layouts.engine.registry.install", {
				fs = {
					symlinkAttributes = function() return { mode = "directory" } end,
					dir = function(path)
						local rows = {}
						if path:match("/Resources$") then rows = layouts
						elseif path:match("/Keyboard Layouts$") then rows = { "Custom.bundle" } end
						local position = 0
						return function()
							position = position + 1
							return rows[position]
						end
					end,
				},
			})
			local names = install.bundle_keylayout_names()
			helpers.assert_true(names.first)
			layouts = { "second.keylayout" }
			names = install.bundle_keylayout_names()
			helpers.assert_nil(names.first)
			helpers.assert_true(names.second)
		end, debug.traceback)
		io.popen = original_popen
		package.loaded["core.fs.adapters.file_system"], package.loaded["core.fs.engine.dir"] = original_fs, original_dir
		if not ok then error(err, 0) end
	end)

	helpers.it("does not publish a partial native resource enumeration", function()
		local original_popen = io.popen
		local original_fs, original_dir = package.loaded["core.fs.adapters.file_system"], package.loaded["core.fs.engine.dir"]
		package.loaded["core.fs.adapters.file_system"], package.loaded["core.fs.engine.dir"] = nil, nil
		local ok, err = xpcall(function()
			local scans, fail_stat, fail_find = 0, false, false
			io.popen = function()
				scans = scans + 1
				local delivered = false
				return { lines = function() return function()
					if delivered then return nil end
					delivered = true
					return "/root/Fallback.bundle/Contents/Resources/fallback.keylayout"
				end end, close = function() return not fail_find end }
			end
			local install = helpers.load_with_stubs("layouts.engine.registry.install", {
				fs = {
					symlinkAttributes = function(path)
						if fail_stat and path:find("Custom.bundle", 1, true) then error("attribute read refused") end
						return { mode = "directory" }
					end,
					dir = function(path)
						if path:match("/Resources$") then error("unreadable") end
						local delivered = false
						return function()
							if delivered then return nil end
							delivered = true
							return "Custom.bundle"
						end
					end,
				},
			})
			helpers.assert_true(install.bundle_keylayout_names().fallback)
			helpers.assert_eq(scans, 2, "both failed native reads must retry via find")
			fail_stat = true
			helpers.assert_true(install.bundle_keylayout_names().fallback)
			helpers.assert_eq(scans, 4, "attribute errors must also retry via find")
			fail_find = true
			helpers.assert_nil(install.bundle_keylayout_names(), "a failed fallback cannot publish a partial index")
		end, debug.traceback)
		io.popen = original_popen
		package.loaded["core.fs.adapters.file_system"], package.loaded["core.fs.engine.dir"] = original_fs, original_dir
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("layout_install: failed listings are not cached", function()
	helpers.it("retries an incomplete listing without reusing its partial result", function()
		local original_popen = io.popen
		local original_dir, original_fs = package.loaded["core.fs.engine.dir"], package.loaded["core.fs.adapters.file_system"]
		package.loaded["core.fs.engine.dir"] = { try_entries = function() return {}, false end }
		package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function() return nil, "error" end }
		local scans = 0
		local ok, err = xpcall(function()
			io.popen = function()
				scans = scans + 1
				local delivered = false
				local succeeded = scans > 1
				return {
					lines = function() return function()
						if delivered then return nil end
						delivered = true
						return "Ergopti_v1.0.0.bundle"
					end end,
					close = function() return succeeded end,
				}
			end
			local install = helpers.load_with_stubs("layouts.engine.registry.install", {
				fs = { attributes = function() return { mode = "directory", size = 1, modification = 1 } end },
			})
			local first, listed = install.highest_installed("/layouts")
			helpers.assert_nil(first)
			helpers.assert_eq(listed, false)
			local second, retried = install.highest_installed("/layouts")
			helpers.assert_eq(second.name, "Ergopti_v1.0.0.bundle")
			helpers.assert_eq(retried, true)
			helpers.assert_eq(scans, 2)
		end, debug.traceback)
		io.popen = original_popen
		package.loaded["core.fs.engine.dir"], package.loaded["core.fs.adapters.file_system"] = original_dir, original_fs
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("layout_install: missing optional directories", function()
	helpers.it("proves absence before requesting a directory listing", function()
		local old_dir, old_fs = package.loaded["core.fs.engine.dir"], package.loaded["core.fs.adapters.file_system"]
		local listings = 0
		package.loaded["core.fs.engine.dir"] = { try_entries = function() listings = listings + 1; return {}, false end }
		package.loaded["core.fs.adapters.file_system"] = { classify_no_follow = function() return nil, "absent" end }
		local ok, err = xpcall(function()
			local install = helpers.load_with_stubs("layouts.engine.registry.install")
			local result, listed = install.highest_installed("/missing")
			helpers.assert_nil(result)
			helpers.assert_true(listed)
			helpers.assert_eq(install.bundle_keylayout_names(), {})
			helpers.assert_eq(listings, 0, "a proven missing scope needs no error-producing listing")
		end, debug.traceback)
		package.loaded["core.fs.engine.dir"], package.loaded["core.fs.adapters.file_system"] = old_dir, old_fs
		if not ok then error(err, 0) end
	end)
end)
