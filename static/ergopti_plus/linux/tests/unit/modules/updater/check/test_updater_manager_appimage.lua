--- tests/unit/modules/updater/check/test_updater_manager_appimage.lua

--- ==============================================================================
--- MODULE: Updater Manager, AppImage Installation
--- DESCRIPTION:
--- An AppImage installation updates from the release's AppImage asset, not from
--- the tarball (maintainer decision of 2026-11-26): the manager selects the
--- AppImage's own asset, checksum and signature, downloads and verifies it
--- through modules/updater/appimage_update.lua, swaps it over the user's file
--- on install and restarts on that file. A release that publishes no AppImage
--- checksum is announced, never installed in place.
--- ==============================================================================

local helpers = require("tests.helpers")

local ROOT = "https://github.com/adrienm7/ergopti/releases/download/"
local IMAGE = "/home/user/Apps/ErgoptiPlus-x86_64.AppImage"

local M = helpers.load_module("modules.updater.manager")

--- A release list body for `tag`, carrying the named assets of this repository.
local function body(tag, names)
	local assets = {}
	for _, name in ipairs(names) do
		assets[#assets + 1] = '{"name":"' .. name .. '","browser_download_url":"' .. ROOT .. tag .. "/" .. name
			.. '","size":1234}'
	end
	return '[{"tag_name":"' .. tag .. '","body":"notes","draft":false,"prerelease":false,'
		.. '"published_at":"2026-11-26T00:00:00Z","assets":[' .. table.concat(assets, ",") .. ']}]'
end

local APPIMAGE_ASSETS = { M.LINUX_APPIMAGE_NAME, M.LINUX_APPIMAGE_CHECKSUM_NAME, M.LINUX_APPIMAGE_NAME .. ".sig" }
local BUNDLE_ASSETS = { M.LINUX_ASSET_NAME, M.LINUX_CHECKSUM_ASSET_NAME }

--- Runs fn with the manager believing it runs from `context`, then restores it.
local function with_installation(context, fn)
	local saved = { resolve = M._resolve_installation, version = M.current_version, flow = M._appimage_flow,
		defer = M._appimage_defer }
	M._resolve_installation = function() return context end
	M.current_version = function() return "3.0.0" end
	M._appimage_defer = false
	M.clear_cached_release()
	local ok, problem = pcall(fn)
	M.clear_cached_release()
	M._resolve_installation, M.current_version, M._appimage_flow, M._appimage_defer =
		saved.resolve, saved.version, saved.flow, saved.defer
	if not ok then error(problem, 0) end
end

local APPIMAGE = { kind = "appimage", launcher = IMAGE, appimage = IMAGE }

--- A flow fake recording its calls, whose stage() answers with `outcome`.
local function fake_flow(outcome)
	local flow = { calls = {}, refusal_answer = nil }
	function flow.refusal(image)
		flow.calls[#flow.calls + 1] = "refusal"
		if flow.refusal_answer then return nil, flow.refusal_answer end
		return { path = image }
	end
	function flow.stage(release, image, callback)
		flow.calls[#flow.calls + 1] = "stage " .. release.download_url .. " " .. tostring(image)
		callback(outcome.staged, outcome.err, outcome.stage)
		return outcome.staged ~= nil
	end
	function flow.commit(staged)
		flow.calls[#flow.calls + 1] = "commit " .. staged.path
		return outcome.installed ~= false, outcome.detail
	end
	function flow.discard(staged) flow.calls[#flow.calls + 1] = "discard " .. staged.path end
	function flow.cancel() flow.calls[#flow.calls + 1] = "cancel"; return true end
	return flow
end

helpers.describe("updater (linux): an AppImage installation updates from its own asset", function()
	helpers.it("(appimage-manager-assets) offers the AppImage, its checksum and its signature", function()
		with_installation(APPIMAGE, function()
			helpers.assert_true(M._process_release_response(body("v4.0.0", APPIMAGE_ASSETS), "main"))
			local release = M.get_cached_release()
			helpers.assert_eq(release.download_url, ROOT .. "v4.0.0/" .. M.LINUX_APPIMAGE_NAME)
			helpers.assert_eq(release.checksum_url, ROOT .. "v4.0.0/" .. M.LINUX_APPIMAGE_CHECKSUM_NAME)
			helpers.assert_eq(release.signature_url, ROOT .. "v4.0.0/" .. M.LINUX_APPIMAGE_NAME .. ".sig")
			helpers.assert_nil(release.check_only)
			local record = M.release_record(body("v4.0.0", APPIMAGE_ASSETS):sub(2, -2))
			helpers.assert_eq(record.download_url, release.download_url, "the Versions window selects the same asset")
		end)
	end)

	helpers.it("(appimage-manager-assets) a standalone install keeps the tarball", function()
		with_installation({ kind = "standalone" }, function()
			local both = {}
			for _, name in ipairs(BUNDLE_ASSETS) do both[#both + 1] = name end
			for _, name in ipairs(APPIMAGE_ASSETS) do both[#both + 1] = name end
			helpers.assert_true(M._process_release_response(body("v4.0.0", both), "main"))
			helpers.assert_eq(M.get_cached_release().download_url, ROOT .. "v4.0.0/" .. M.LINUX_ASSET_NAME)
		end)
	end)

	helpers.it("(appimage-manager-assets) a release without the AppImage checksum is announced, never installed", function()
		with_installation(APPIMAGE, function()
			helpers.assert_true(M._process_release_response(body("v4.0.0", BUNDLE_ASSETS), "main"))
			local release = M.get_cached_release()
			helpers.assert_eq(release.tag, "v4.0.0")
			helpers.assert_eq(release.check_only, true)
			helpers.assert_eq(release.download_url, "")
			M._appimage_flow = fake_flow({})
			helpers.assert_eq(M.installation_refusal(), "no_release_asset")
		end)
	end)

	helpers.it("(appimage-manager-refusal) names the refusal of the moment, and nothing for other kinds", function()
		with_installation(APPIMAGE, function()
			local flow = fake_flow({})
			M._appimage_flow = flow
			helpers.assert_nil(M.installation_refusal())
			flow.refusal_answer = "folder_not_writable"
			helpers.assert_eq(M.installation_refusal(), "folder_not_writable")
		end)
		with_installation({ kind = "package" }, function()
			helpers.assert_nil(M.installation_refusal())
		end)
	end)
end)

helpers.describe("updater (linux): the AppImage download and install through the manager", function()
	helpers.it("(appimage-manager-install) downloads, installs over the user's file and restarts on it", function()
		with_installation(APPIMAGE, function()
			helpers.assert_true(M._process_release_response(body("v4.0.0", APPIMAGE_ASSETS), "main"))
			local release = M.get_cached_release()
			local staged = { path = "/home/user/Apps/.stage.part", tag = "v4.0.0", target = { path = IMAGE } }
			local flow = fake_flow({ staged = staged })
			M._appimage_flow = flow
			local got = {}
			helpers.assert_true(M.download_update(release.download_url, function(path, err, stage)
				got = { path = path, err = err, stage = stage }
			end))
			helpers.assert_eq(got.path, staged.path)
			helpers.assert_eq(M.get_state(), "available")
			helpers.assert_eq(flow.calls[#flow.calls], "stage " .. release.download_url .. " " .. IMAGE)
			local installed = {}
			helpers.assert_true(M.install_update_async(staged.path, function(ok, detail)
				installed = { ok = ok, detail = detail }
			end, function() return true end))
			helpers.assert_eq(installed.ok, true)
			helpers.assert_eq(flow.calls[#flow.calls], "commit " .. staged.path)
			helpers.assert_eq(M.installed_launcher(), IMAGE, "the restart runs the file the user owns")
			helpers.assert_eq(M.installed_root(), IMAGE, "the restart watcher restores <file>.old on a failed start")
			helpers.assert_eq(M.get_state(), "idle")
		end)
	end)

	helpers.it("(appimage-manager-install) a failed swap keeps the offer and reports why", function()
		with_installation(APPIMAGE, function()
			M._process_release_response(body("v4.0.0", APPIMAGE_ASSETS), "main")
			local release = M.get_cached_release()
			local staged = { path = "/home/user/Apps/.stage.part", tag = "v4.0.0", target = { path = IMAGE } }
			M._appimage_flow = fake_flow({ staged = staged, installed = false, detail = "rename refused" })
			M.download_update(release.download_url, function() end)
			local installed = {}
			helpers.assert_true(M.install_update_async(staged.path, function(ok, detail)
				installed = { ok = ok, detail = detail }
			end, function() return true end))
			helpers.assert_eq(installed.ok, false)
			helpers.assert_eq(installed.detail, "rename refused")
			helpers.assert_eq(M.get_state(), "available", "the offer stays, so the menu still says « Update now »")
		end)
	end)

	helpers.it("(appimage-manager-install) a refused verification reaches the caller with its stage", function()
		with_installation(APPIMAGE, function()
			M._process_release_response(body("v4.0.0", APPIMAGE_ASSETS), "main")
			local release = M.get_cached_release()
			M._appimage_flow = fake_flow({ err = "update signature refused: mismatch", stage = "signature" })
			local got = {}
			M.download_update(release.download_url, function(path, err, stage) got = { path = path, err = err, stage = stage } end)
			helpers.assert_nil(got.path)
			helpers.assert_eq(got.stage, "signature")
			helpers.assert_eq(M.get_state(), "available")
		end)
	end)

	helpers.it("(appimage-manager-install) the install is refused for a file the update was not staged for", function()
		with_installation(APPIMAGE, function()
			M._process_release_response(body("v4.0.0", APPIMAGE_ASSETS), "main")
			local release = M.get_cached_release()
			local staged = { path = "/home/user/Apps/.stage.part", tag = "v4.0.0", target = { path = IMAGE } }
			M._appimage_flow = fake_flow({ staged = staged })
			M.download_update(release.download_url, function() end)
			helpers.assert_eq(M.install_update_async("/home/user/Apps/other.part", function() end, function() return true end), false)
			helpers.assert_eq(M.install_update_async(staged.path, function() end, function() return false end), false,
				"the offer's consent admits the install")
		end)
	end)

	helpers.it("(appimage-manager-install) clearing the offer removes the staged file", function()
		with_installation(APPIMAGE, function()
			M._process_release_response(body("v4.0.0", APPIMAGE_ASSETS), "main")
			local release = M.get_cached_release()
			local staged = { path = "/home/user/Apps/.stage.part", tag = "v4.0.0", target = { path = IMAGE } }
			local flow = fake_flow({ staged = staged })
			M._appimage_flow = flow
			M.download_update(release.download_url, function() end)
			helpers.assert_true(M.clear_cached_release())
			helpers.assert_eq(flow.calls[#flow.calls], "discard " .. staged.path)
		end)
	end)

	helpers.it("(appimage-manager-install) a Cancel during the download stops it and keeps the offer", function()
		with_installation(APPIMAGE, function()
			M._process_release_response(body("v4.0.0", APPIMAGE_ASSETS), "main")
			local release = M.get_cached_release()
			local flow = fake_flow({})
			function flow.stage() flow.calls[#flow.calls + 1] = "stage held"; return true end
			M._appimage_flow = flow
			helpers.assert_true(M.download_update(release.download_url, function() end))
			helpers.assert_eq(M.get_state(), "downloading")
			helpers.assert_true(M.cancel_update())
			helpers.assert_eq(flow.calls[#flow.calls], "cancel")
			helpers.assert_eq(M.get_state(), "available")
		end)
	end)
end)
