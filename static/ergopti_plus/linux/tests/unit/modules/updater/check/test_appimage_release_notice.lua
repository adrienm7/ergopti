--- tests/unit/modules/updater/check/test_appimage_release_notice.lua

--- ==============================================================================
--- MODULE: AppImage Release Announcement
--- DESCRIPTION:
--- An AppImage replaces its own file, so its announcement is the plain one; a
--- refusal of the moment (and a package or a Flatpak) names its own way to
--- update and the release page to download it from.
--- ==============================================================================

local helpers = require("tests.helpers")
local InstallOrigin = require("modules.updater.install_origin")

local PAGE = "https://example.invalid/owner/repo/releases"

--- A locale lookup that names the key it was asked for.
local function get(key)
	if key == "updater.tray_new_version_body" then return "Version {1} is available." end
	return "<" .. key .. ">"
end

helpers.describe("updater (linux): the AppImage release announcement", function()
	helpers.it("(appimage-update-announced) an AppImage that replaces itself gets the plain announcement", function()
		helpers.assert_eq(InstallOrigin.release_notice({ tag = "v1.4.0" }, "appimage", get, PAGE),
			"Version v1.4.0 is available.")
	end)

	helpers.it("(appimage-update-announced) a refused AppImage names its reason and the download page", function()
		helpers.assert_eq(InstallOrigin.release_notice({ tag = "v1.4.0" }, "appimage", get, PAGE, "no_release_asset"),
			"Version v1.4.0 is available. <changelog_window.install_blocked_appimage> " .. PAGE .. "/tag/v1.4.0")
		helpers.assert_eq(InstallOrigin.release_notice({ tag = "v1.4.0" }, "appimage", get, PAGE, "folder_not_writable"),
			"Version v1.4.0 is available. <changelog_window.install_blocked_appimage_folder> " .. PAGE .. "/tag/v1.4.0")
	end)

	helpers.it("(appimage-update-announced) a package notice names its manager and the page", function()
		helpers.assert_eq(InstallOrigin.release_notice({ tag = "v1.4.0" }, "package", get, PAGE),
			"Version v1.4.0 is available. <changelog_window.install_blocked_package> " .. PAGE .. "/tag/v1.4.0")
	end)

	helpers.it("(appimage-update-announced) a standalone notice stays the plain announcement", function()
		helpers.assert_eq(InstallOrigin.release_notice({ tag = "v1.4.0" }, "standalone", get, PAGE),
			"Version v1.4.0 is available.")
	end)

	helpers.it("(appimage-update-announced) only a package or a Flatpak leaves the checks to its manager", function()
		helpers.assert_true(InstallOrigin.checks_for_releases("standalone"))
		helpers.assert_true(InstallOrigin.checks_for_releases("appimage"))
		helpers.assert_eq(InstallOrigin.checks_for_releases("package"), false)
		helpers.assert_eq(InstallOrigin.checks_for_releases("flatpak"), false)
	end)

	helpers.it("(appimage-update-announced) a refused kind's notice without a page is a caller bug", function()
		helpers.assert_eq(pcall(InstallOrigin.release_notice, { tag = "v1.4.0" }, "appimage", get, nil, "no_release_asset"), false)
	end)
end)
