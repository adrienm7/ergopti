--- tests/unit/core/fs/engine/test_volume_locality.lua

--- ==============================================================================
--- MODULE: Volume Locality Classification
--- DESCRIPTION:
--- Feeds fake mounted-volume tables to the pure classifier that decides whether
--- the configuration folder is on a network volume (config-folder-network).
--- ==============================================================================

-- The application folder names, from the generated app_dirs table.
local XDG_FOLDER = require("core.fs._generated.app_dirs").linux.folder_name
local helpers = require("tests.helpers")
local VolumeLocality = require("core.fs.engine.volume_locality")

--- A volume table with a local APFS root and one mount per network protocol.
--- @return table volumes
local function volumes()
	return {
		["/"] = { NSURLVolumeIsLocalKey = true, NSURLVolumeLocalizedFormatDescriptionKey = "APFS" },
		["/Volumes/share"] = { NSURLVolumeIsLocalKey = false, NSURLVolumeLocalizedFormatDescriptionKey = "SMB" },
		["/Volumes/nfs"] = { NSURLVolumeIsLocalKey = false },
		["/Volumes/afp"] = { NSURLVolumeIsLocalKey = false },
		["/Volumes/dav"] = { NSURLVolumeIsLocalKey = false },
		["/Volumes/USB"] = { NSURLVolumeIsLocalKey = true },
		["/Volumes/odd"] = {},
	}
end

helpers.describe("volume locality (config-folder-network)", function()
	helpers.it("keeps a folder on the local APFS volume local", function()
		helpers.assert_eq(VolumeLocality.classify("/Users/me/.config/" .. XDG_FOLDER .. "/", volumes()), "local")
		helpers.assert_eq(VolumeLocality.classify("/Volumes/USB/cfg", volumes()), "local")
	end)

	helpers.it("reports SMB, NFS, AFP and WebDAV mounts as network", function()
		for _, mount in ipairs({ "share", "nfs", "afp", "dav" }) do
			local locality, matched = VolumeLocality.classify("/Volumes/" .. mount .. "/ergopti/", volumes())
			helpers.assert_eq(locality, "network", mount)
			helpers.assert_eq(matched, "/Volumes/" .. mount)
		end
	end)

	helpers.it("matches the longest mount point, not a shared name prefix", function()
		helpers.assert_eq(VolumeLocality.classify("/Volumes/shared-local/cfg", volumes()), "local",
			"/Volumes/shared-local is not inside /Volumes/share")
		helpers.assert_eq(VolumeLocality.classify("/Volumes/share", volumes()), "network",
			"the mount point itself is on the share")
	end)

	helpers.it("follows a symlink from the home folder into a share", function()
		local resolve = function(path)
			if path:sub(1, 15) == "/Users/me/share" then return "/Volumes/share" .. path:sub(16) end
			return path
		end
		helpers.assert_eq(VolumeLocality.classify("/Users/me/share/ergopti/", volumes(), resolve),
			"network")
	end)

	helpers.it("does not guess: cloud folders are local, a missing key or table is unknown", function()
		helpers.assert_eq(VolumeLocality.classify(
			"/Users/me/Library/Mobile Documents/com~apple~CloudDocs/ergopti/", volumes()), "local")
		helpers.assert_eq(VolumeLocality.classify("/Users/me/Dropbox/ergopti/", volumes()), "local")
		helpers.assert_eq(VolumeLocality.classify("/Volumes/odd/cfg", volumes()), "unknown")
		helpers.assert_eq(VolumeLocality.classify("/x", nil), "unknown")
		helpers.assert_eq(VolumeLocality.classify("relative/cfg", volumes()), "unknown")
		helpers.assert_eq(VolumeLocality.classify("/x", { ["/Volumes/share"] = { NSURLVolumeIsLocalKey = false } }),
			"unknown", "a folder no volume covers")
	end)
end)

return true
