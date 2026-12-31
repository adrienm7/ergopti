--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_manifest_and_cache.lua

--- ==============================================================================
--- MODULE: Karabiner Onboarding Manifest And Cache
--- DESCRIPTION:
--- Pins which version pin keyboard/engine/runtime/onboarding.lua accepts, where
--- it caches the DMG, and which earlier downloads it deletes.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppDirs = require("core.fs._generated.app_dirs")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local PINNED = "Karabiner-Elements-16.0.0.dmg"

--- Runs a call with dofile answering a chosen manifest.
--- @param answer function fn(path) replacing dofile.
--- @param run function Call to run.
--- @return any result
local function with_dofile(answer, run)
	local original = dofile
	_G.dofile = answer
	local ok, result = pcall(run)
	_G.dofile = original
	if not ok then error(result, 0) end
	return result
end

--- A complete manifest, with some fields replaced.
--- @param changes table|nil Replaced fields.
--- @return table manifest
local function manifest(changes)
	local fields = { version = "16.0.0", file_name = PINNED, sha256 = "ab", source_url = "https://x/y.dmg", bytes = 1 }
	for key, value in pairs(changes or {}) do fields[key] = value end
	return fields
end





-- ==================================
-- ==================================
-- ======= 1/ The Version Pin =======
-- ==================================
-- ==================================

helpers.describe("karabiner onboarding: version pin", function()
	helpers.it("reads the pin shipped with the application", function()
		local open = io.open
		World.run({ bare = true }, function(world)
			local fixture_open = io.open
			io.open = open
			local ok, loaded = pcall(world.onboarding.load_manifest)
			io.open = fixture_open
			helpers.assert_true(ok, tostring(loaded))
			helpers.assert_true(loaded.version:match("^%d+%.%d+%.%d+$") ~= nil, loaded.version)
			helpers.assert_eq(#loaded.sha256, 64)
			helpers.assert_eq(world.onboarding.manifest_is_unpinned(loaded), false)
			World.assert_last_line(world, "debug",
				"Manifest loaded: version=" .. loaded.version .. " file=" .. loaded.file_name .. ".")
		end)
	end)

	helpers.it("accepts a complete pin of one byte or more", function()
		World.run({ bare = true }, function(world)
			local pin = manifest()
			local loaded = with_dofile(function() return pin end, world.onboarding.load_manifest)
			helpers.assert_eq(loaded, pin)
			helpers.assert_eq(#world.lines, 1)
		end)
	end)

	helpers.it("refuses a pin with a missing or malformed field", function()
		for label, changes in pairs({
			version = { version = 16 }, file_name = { file_name = false }, sha256 = { sha256 = 0 },
			source_url = { source_url = false }, ["no size"] = { bytes = "1" }, ["an empty size"] = { bytes = 0 },
			["a negative size"] = { bytes = -4 }, ["a fractional size"] = { bytes = 2.5 },
		}) do
			World.run({ bare = true }, function(world)
				helpers.assert_nil(with_dofile(function() return manifest(changes) end, world.onboarding.load_manifest), label)
				helpers.assert_eq(world.lines, { "error|" .. World.TAG
					.. "|Vendor manifest missing required fields (version/file_name/sha256/source_url/bytes)." }, label)
			end)
		end
	end)

	helpers.it("says which file it could not read, and why", function()
		for reason, answer in pairs({
			["no such file"] = function() error("no such file", 0) end,
			["7"] = function() return 7 end,
		}) do
			World.run({ bare = true }, function(world)
				local asked
				helpers.assert_nil(with_dofile(function(path) asked = path; return answer() end, world.onboarding.load_manifest))
				helpers.assert_true(asked:match("/vendor/karabiner%-elements/manifest%.lua$") ~= nil, asked)
				helpers.assert_eq(world.lines,
					{ "error|" .. World.TAG .. "|Vendor manifest unreadable at '" .. asked .. "': " .. reason .. "." })
			end)
		end
	end)

	helpers.it("looks beside the working folder when its own folder is unknown", function()
		World.run({ bare = true, before_load = function()
			package.loaded["core.fs.engine.native_path"] = { directory_prefix = function() return nil end }
		end }, function(world)
			local asked
			with_dofile(function(path) asked = path end, world.onboarding.load_manifest)
			helpers.assert_eq(asked, "./../../../vendor/karabiner-elements/manifest.lua")
		end)
	end)

	helpers.it("tells a pin the maintainer has not filled yet", function()
		World.run({ bare = true }, function(world)
			local unpinned = world.onboarding.manifest_is_unpinned
			helpers.assert_eq(unpinned(manifest()), false)
			helpers.assert_eq(unpinned(manifest({ version = "TODO" })), true)
			helpers.assert_eq(unpinned(manifest({ sha256 = "TODO" })), true)
			helpers.assert_eq(unpinned(manifest({ file_name = "TODO.dmg" })), true)
			helpers.assert_eq(unpinned(manifest({ file_name = "Karabiner-TODO.dmg" })), true)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ The Cache =======
-- ============================
-- ============================

helpers.describe("karabiner onboarding: download cache", function()
	helpers.it("caches the DMG in the application's cache folder of the user's home", function()
		local getenv = os.getenv
		for _, home in ipairs({ "/Users/test", false }) do
			World.run({ bare = true, before_load = function()
				os.getenv = function(name) if name == "HOME" then return home or nil end return getenv(name) end
			end }, function(world)
				os.getenv = getenv
				helpers.assert_eq(world.onboarding.get_cache_dmg_path(manifest()),
					(home or "") .. "/" .. AppDirs.macos.cache_relative .. "/karabiner-elements/" .. PINNED)
			end)
		end
	end)

	helpers.it("deletes only the DMGs of earlier pins", function()
		World.run({ bare = true }, function(world)
			local removed = {}
			local count = world.onboarding.retire_superseded_dmgs(manifest(), "/cache/Karabiner-Elements-current.dmg", {
				list = function(dir)
					helpers.assert_eq(dir, "/cache/")
					return { "Karabiner-Elements-15.0.0.dmg", 42, PINNED, "Karabiner-Elements-current.dmg", "notes.txt",
						"Karabiner-Elements-.dmg", "Karabiner-Elements-15.0.0.dmg.ID.part", "Karabiner-Elements-14.0.0.dmg" }
				end,
				remove = function(path) removed[#removed + 1] = path; return true end,
			})
			helpers.assert_eq(count, 2)
			helpers.assert_eq(removed, { "/cache/Karabiner-Elements-15.0.0.dmg", "/cache/Karabiner-Elements-14.0.0.dmg" })
			helpers.assert_eq(world.lines, {
				"success|" .. World.TAG .. "|Superseded Karabiner DMG Karabiner-Elements-15.0.0.dmg removed from the cache.",
				"success|" .. World.TAG .. "|Superseded Karabiner DMG Karabiner-Elements-14.0.0.dmg removed from the cache.",
			})
		end)
	end)

	helpers.it("counts only what it deleted and says what it could not", function()
		World.run({ bare = true }, function(world)
			local count = world.onboarding.retire_superseded_dmgs(manifest(), "/cache/" .. PINNED, {
				list = function() return { "Karabiner-Elements-15.0.0.dmg" } end,
				remove = function() return nil, "busy" end,
			})
			helpers.assert_eq(count, 0)
			helpers.assert_eq(world.lines, { "error|" .. World.TAG
				.. "|The superseded Karabiner DMG Karabiner-Elements-15.0.0.dmg could not be removed: busy." })
		end)
	end)

	helpers.it("lists and deletes on the real disk without given ports", function()
		World.run({ bare = true }, function(world)
			local FsDir = require("core.fs.engine.dir")
			FsDir.try_entries = function(dir) return dir == "/cache/" and { "Karabiner-Elements-15.0.0.dmg" } or {}, true end
			helpers.assert_eq(world.onboarding.retire_superseded_dmgs(manifest(), "/cache/" .. PINNED), 1)
			helpers.assert_eq(world.calls.removes, { "/cache/Karabiner-Elements-15.0.0.dmg" })
		end)
	end)

	helpers.it("deletes nothing from a cache it could not list entirely", function()
		World.run({ bare = true }, function(world)
			require("core.fs.engine.dir").try_entries = function()
				return { "Karabiner-Elements-15.0.0.dmg" }, false, "interrupted"
			end
			helpers.assert_eq(world.onboarding.retire_superseded_dmgs(manifest(), "/cache/" .. PINNED), 0)
			helpers.assert_eq(world.calls.removes, {})
			World.assert_last_line(world, "error", "The Karabiner DMG cache /cache/ cannot be listed: interrupted.")
		end)
	end)
end)
