--- tests/unit/updater/engine/check/test_manager_appimage_release.lua

--- ==============================================================================
--- MODULE: Release Handed to the AppImage Stage (Linux)
--- DESCRIPTION:
--- The stage that downloads and verifies an AppImage receives the release as
--- it was chosen: its signature address and the demand for a signature, and
--- nothing that is not a usable value.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

--- The release the stage was given, and whether the download started.
local function staged(release)
	local h = Transport.boot()
	h.manager._resolve_installation = function() return { kind = "appimage", appimage = "/apps/App.AppImage" } end
	local seen = {}
	h.manager._appimage_flow = {
		stage = function(given) seen.release = given; return true end,
		refusal = function() return nil end, discard = function() end, cancel = function() end,
	}
	local started = h.manager.download_release(release, function() end)
	return seen.release, started
end

local function release(change)
	local made = { tag = "v2.0.0", download_url = "u", checksum_url = "c" }
	for key, value in pairs(change or {}) do made[key] = value end
	return made
end

helpers.describe("AppImage stage release", function()
	helpers.it("(appimage-signature) carries the signature address and the demand for it", function()
		local given = staged(release({ signature_url = "s", signature_required = true, body = "notes" }))
		helpers.assert_eq(given, { tag = "v2.0.0", download_url = "u", checksum_url = "c",
			signature_url = "s", signature_required = true })
	end)

	helpers.it("(appimage-signature) drops an unusable address and a demand that is not one", function()
		for index, change in ipairs({ { signature_url = "" }, { signature_url = "s\0t" }, { signature_url = 7 },
			{ signature_required = "yes" }, { signature_required = false }, {} }) do
			helpers.assert_eq(staged(release(change)), release(), "case " .. index)
		end
	end)

	helpers.it("(appimage-signature) starts nothing for a release it cannot pin", function()
		for index, change in ipairs({ { tag = "v\0" }, { download_url = "u\0" }, { checksum_url = "c\0" } }) do
			local given, started = staged(release(change))
			helpers.assert_eq({ given, started }, { nil, false }, "case " .. index)
		end
	end)
end)
