--- tests/unit/core/fs/engine/bounds/test_volume_locality_boundaries.lua

--- ==============================================================================
--- MODULE: Volume Locality Boundaries
--- DESCRIPTION:
--- Both returned values of the classifier, for paths at the edge of a mount
--- point, malformed volume tables and resolvers that cannot answer.
---
--- WHY: "network" warns the user that their configuration folder is slow and may
--- vanish, and names the mount. A guess on missing facts warns about a local
--- disk; the wrong mount sends them to the wrong share.
--- ==============================================================================

local helpers = require("tests.helpers")
local VolumeLocality = require("core.fs.engine.volume_locality")

local ON_LOCAL, ON_NETWORK = { NSURLVolumeIsLocalKey = true }, { NSURLVolumeIsLocalKey = false }
local DISK = { ["/"] = ON_LOCAL, ["/Volumes/share"] = ON_NETWORK, ["/Volumes/share/usb"] = ON_LOCAL }

--- Builds a resolver with one fixed answer.
local function answers(value) return function() return value end end

helpers.describe("volume locality answers", function()
	for _, case in ipairs({
		{ "the disk root", "/", DISK, nil, "local", "/" },
		{ "a path of separators", "///", DISK, nil, "local", "/" },
		{ "a folder under the root only", "/Volumes", DISK, nil, "local", "/" },
		{ "a name that extends the mount", "/Volumes/share2", DISK, nil, "local", "/" },
		{ "the mount itself with separators", "/Volumes/share//", DISK, nil, "network", "/Volumes/share" },
		{ "a folder in the mount", "/Volumes/share/a", DISK, nil, "network", "/Volumes/share" },
		{ "a mount inside a mount", "/Volumes/share/usb/a", DISK, nil, "local", "/Volumes/share/usb" },
		{ "a mount spelled with a separator", "/m/a", { ["/"] = ON_LOCAL, ["/m/"] = ON_NETWORK }, nil, "network", "/m/" },
		{ "a volume without the key", "/a", { ["/"] = {} }, nil, "unknown", "/" },
		{ "a volume whose key is not a boolean", "/a", { ["/"] = { NSURLVolumeIsLocalKey = "false" } }, nil, "unknown", "/" },
		{ "volume facts that are not a table", "/a", { ["/"] = true }, nil, "unknown", nil },
		{ "a path no volume covers", "/a", { ["/b"] = ON_NETWORK }, nil, "unknown", nil },
		{ "no volume", "/a", {}, nil, "unknown", nil },
		{ "a volume table that is not a table", "/a", "volumes", nil, "unknown", nil },
		{ "a relative path", "Volumes/share", DISK, nil, "unknown", nil },
		{ "an empty path", "", DISK, nil, "unknown", nil },
		{ "a path that is not a string", 7, DISK, nil, "unknown", nil },
		{ "mount keys that are not absolute paths", "/a", { [1] = ON_NETWORK, a = ON_NETWORK, ["/"] = ON_LOCAL }, nil,
			"local", "/" },
		{ "only a relative mount key", "/a", { ["a"] = ON_NETWORK, [""] = ON_NETWORK }, nil, "unknown", nil },
		{ "a link into the share", "/home/x", DISK, answers("/Volumes/share/x/"), "network", "/Volumes/share" },
		{ "a link out of the share", "/Volumes/share/x", DISK, answers("/home/x"), "local", "/" },
		{ "an unresolved path", "/Volumes/share/x", DISK, answers(nil), "network", "/Volumes/share" },
		{ "a relative resolution", "/Volumes/share/x", DISK, answers("home/x"), "network", "/Volumes/share" },
		{ "a resolution that is not a string", "/Volumes/share/x", DISK, answers(7), "network", "/Volumes/share" },
		{ "a resolver that is not a function", "/Volumes/share/x", DISK, "resolver", "network", "/Volumes/share" },
	}) do
		helpers.it("classifies " .. case[1] .. " as " .. case[5], function()
			local locality, mount = VolumeLocality.classify(case[2], case[3], case[4])
			helpers.assert_eq(locality, case[5])
			helpers.assert_eq(mount, case[6])
		end)
	end

	helpers.it("resolves the exact path it was given, once", function()
		local seen = {}
		VolumeLocality.classify("/Volumes/share/x/", DISK, function(...) seen[#seen + 1] = { ... }; return nil end)
		helpers.assert_eq(seen, { { "/Volumes/share/x/" } })
	end)
end)

return true
