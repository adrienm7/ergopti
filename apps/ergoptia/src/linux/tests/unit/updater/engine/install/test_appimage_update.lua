--- tests/unit/updater/engine/install/test_appimage_update.lua

--- ==============================================================================
--- MODULE: AppImage Self-Update Tests
--- DESCRIPTION:
--- An AppImage replaces its own file from the release's AppImage asset
--- (maintainer decision of 2026-11-26). Every refusal is replayed over an
--- in-memory file system and transport: a digest or signature that does not
--- match, a file that is not an AppImage, a folder the user cannot write, a
--- target swapped while the update was staged, a backup that cannot be taken
--- and a cancellation; the happy path proves the atomic swap, the kept
--- previous file and the permission bits.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fake = require("tests.support.updater.appimage_fake")

local IMAGE, DIRECTORY, DOWNLOAD_URL, CHECKSUM_URL = Fake.IMAGE, Fake.DIRECTORY, Fake.DOWNLOAD_URL, Fake.CHECKSUM_URL
local SIGNATURE_URL, NEW_IMAGE, OLD_IMAGE, sha = Fake.SIGNATURE_URL, Fake.NEW_IMAGE, Fake.OLD_IMAGE, Fake.sha
local build, stage = Fake.build, Fake.stage

helpers.describe("updater (linux): the AppImage replaces its own file", function()
	helpers.it("(appimage-update-swap) stages, verifies and swaps atomically, keeping the previous file", function()
		local updater, state = build()
		local result = stage(updater, state)
		helpers.assert_true(result.started)
		helpers.assert_eq(result.called, 1)
		helpers.assert_type(result.staged, "table", tostring(result.err))
		helpers.assert_eq(result.staged.path, DIRECTORY .. "/.Ergoptia-x86_64.AppImage.4242.ergopti-update.part",
			"the stage is a hidden sibling in the target's own folder, so rename(2) stays atomic")
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE, "nothing replaces the file before the swap")
		helpers.assert_eq(state.decided.asset.sha256, sha(NEW_IMAGE))
		helpers.assert_eq(state.decided.asset.size, #NEW_IMAGE, "the signature binds the exact size")
		helpers.assert_eq(state.decided.text, "signature-ok")
		local installed, detail = updater.commit(result.staged)
		helpers.assert_true(installed, tostring(detail))
		helpers.assert_eq(state.files[IMAGE].content, NEW_IMAGE)
		helpers.assert_eq(state.files[IMAGE .. ".old"].content, OLD_IMAGE, "the previous file stays as <file>.old")
		helpers.assert_nil(state.files[result.staged.path], "no stage is left behind")
	end)

	helpers.it("(appimage-update-swap) keeps the target's permissions and forces the owner's execute bit", function()
		local updater, state = build()
		state.files[IMAGE].mode = 33152 -- 0100600: a file that cannot run
		local result = stage(updater, state)
		helpers.assert_eq(state.files[result.staged.path].mode % 4096, 448 --[[ 0700 ]],
			"read and write kept, owner execute added")
		local keep, keep_state = build()
		keep_state.files[IMAGE].mode = 33261 -- 0100755
		local kept = stage(keep, keep_state)
		helpers.assert_eq(keep_state.files[kept.staged.path].mode % 4096, 493 --[[ 0755 ]])
	end)

	helpers.it("(appimage-update-swap) flushes the stage and its folder around the swap", function()
		local updater, state = build()
		local result = stage(updater, state)
		updater.commit(result.staged)
		local joined = table.concat(state.calls, "\n")
		helpers.assert_contains(joined, "fsync " .. result.staged.path)
		helpers.assert_contains(joined, "fsync " .. DIRECTORY)
		helpers.assert_true(joined:find("rename " .. result.staged.path .. " " .. IMAGE, 1, true) ~= nil)
	end)

	helpers.it("(appimage-update-swap) replaces an older .old backup", function()
		local updater, state = build()
		state.files[IMAGE .. ".old"] = { content = "older", ino = 7, dev = 1, mode = 33261 }
		local result = stage(updater, state)
		helpers.assert_true(updater.commit(result.staged))
		helpers.assert_eq(state.files[IMAGE .. ".old"].content, OLD_IMAGE)
	end)

	helpers.it("(appimage-update-swap) replaces the file a symlink names, not the link", function()
		local updater, state = build({ realpath = { ["/home/user/bin/ergopti"] = IMAGE } })
		local result = {}
		updater.stage(state.release, "/home/user/bin/ergopti", function(staged, err) result.staged, result.err = staged, err end)
		helpers.assert_type(result.staged, "table", tostring(result.err))
		helpers.assert_eq(result.staged.target.path, IMAGE)
	end)
end)

helpers.describe("updater (linux): the AppImage update refuses before it replaces anything", function()
	helpers.it("(appimage-update-refusal) a digest that differs deletes the stage", function()
		local updater, state = build({ served = {
			[CHECKSUM_URL] = sha("something else"), [DOWNLOAD_URL] = NEW_IMAGE, [SIGNATURE_URL] = "s" } })
		local result = stage(updater, state)
		helpers.assert_nil(result.staged)
		helpers.assert_eq(result.stage, "verify")
		helpers.assert_contains(result.err, "SHA-256")
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
		helpers.assert_nil(state.files[DIRECTORY .. "/.Ergoptia-x86_64.AppImage.4242.ergopti-update.part"])
	end)

	helpers.it("(appimage-update-refusal) a refused signature is named as one and deletes the stage", function()
		local updater, state = build({ signature_refused = true })
		local result = stage(updater, state)
		helpers.assert_nil(result.staged)
		helpers.assert_eq(result.stage, "signature")
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
		for path in pairs(state.files) do helpers.assert_nil(path:match("%.part$"), "no stage is left: " .. path) end
	end)

	helpers.it("(appimage-update-refusal) a missing signature file is handed to the gate, which decides", function()
		local updater, state = build({ served = { [CHECKSUM_URL] = sha(NEW_IMAGE), [DOWNLOAD_URL] = NEW_IMAGE } })
		local result = stage(updater, state)
		helpers.assert_type(result.staged, "table", tostring(result.err))
		helpers.assert_nil(state.decided.text)
		helpers.assert_eq(state.decided.fetch_error, "HTTP 404")
	end)

	helpers.it("(appimage-update-refusal) a feed release requires the signature whatever the policy says", function()
		local updater, state = build()
		state.release.signature_required = true
		stage(updater, state)
		helpers.assert_eq(state.decided.required, true)
	end)

	helpers.it("(appimage-update-refusal) a verified file that is not an AppImage never replaces one", function()
		local not_image = "#!/bin/sh\necho hello\n"
		local updater, state = build({ served = { [CHECKSUM_URL] = sha(not_image), [DOWNLOAD_URL] = not_image } })
		local result = stage(updater, state)
		helpers.assert_nil(result.staged)
		helpers.assert_contains(result.err, "not an AppImage")
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
	end)

	helpers.it("(appimage-update-refusal) a checksum record for another asset is refused before the download", function()
		local updater, state = build({ served = { [CHECKSUM_URL] = "other record", [DOWNLOAD_URL] = NEW_IMAGE } })
		local result = stage(updater, state)
		helpers.assert_nil(result.staged)
		helpers.assert_eq(result.stage, "verify")
		helpers.assert_eq(state.downloads, 0, "nothing is downloaded without a bound digest")
	end)

	helpers.it("(appimage-update-refusal) a folder the user cannot write refuses before any request", function()
		local updater, state = build({ writable = { [IMAGE] = true } })
		local result = stage(updater, state)
		helpers.assert_eq(result.started, false)
		helpers.assert_nil(result.staged)
		helpers.assert_contains(result.err, "folder_not_writable")
		for _, call in ipairs(state.calls) do helpers.assert_nil(call:match("^get "), "no request was made: " .. call) end
		helpers.assert_eq(state.downloads, 0)
		local _, why = updater.refusal(IMAGE)
		helpers.assert_eq(why, "folder_not_writable")
	end)

	helpers.it("(appimage-update-refusal) a file the user cannot write is refused as well", function()
		local updater = build({ writable = { [DIRECTORY] = true } })
		local _, why = updater.refusal(IMAGE)
		helpers.assert_eq(why, "folder_not_writable")
	end)

	helpers.it("(appimage-update-refusal) no APPIMAGE file means no update", function()
		local updater = build()
		helpers.assert_eq(select(2, updater.refusal(nil)), "no_image")
		helpers.assert_eq(select(2, updater.refusal("relative.AppImage")), "no_image")
		helpers.assert_eq(select(2, updater.refusal("/home/user/Apps/absent.AppImage")), "not_a_file")
	end)

	helpers.it("(appimage-update-refusal) a transfer failure is a download failure", function()
		local updater, state = build({ served = { [CHECKSUM_URL] = sha(NEW_IMAGE) } })
		local result = stage(updater, state)
		helpers.assert_nil(result.staged)
		helpers.assert_eq(result.stage, "download")
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
	end)

	helpers.it("(appimage-update-refusal) a second staging while one runs is refused", function()
		local updater, state = build({ hold_download = true })
		local first = stage(updater, state)
		helpers.assert_true(first.started)
		helpers.assert_nil(first.called, "the first transfer is still running")
		local second = stage(updater, state)
		helpers.assert_eq(second.started, false)
		helpers.assert_contains(second.err, "already running")
		state.finish_download()
		helpers.assert_eq(first.called, 1)
	end)
end)

helpers.describe("updater (linux): the AppImage swap guards the user's file", function()
	helpers.it("(appimage-update-swap) a target replaced while the update was staged is not overwritten", function()
		local updater, state = build()
		local result = stage(updater, state)
		-- The user installed another AppImage in between: a new inode under the same name.
		state.files[IMAGE] = { content = OLD_IMAGE .. "-user", ino = 999, dev = 1, mode = 33261 }
		local installed, detail = updater.commit(result.staged)
		helpers.assert_eq(installed, false)
		helpers.assert_contains(detail, "changed while the update was staged")
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE .. "-user")
		helpers.assert_nil(state.files[result.staged.path], "the stale stage is removed")
	end)

	helpers.it("(appimage-update-swap) a backup that cannot be taken keeps the old file and removes the stage", function()
		local updater, state = build({ link_fails = true })
		local result = stage(updater, state)
		local installed, detail = updater.commit(result.staged)
		helpers.assert_eq(installed, false)
		helpers.assert_contains(detail, "could not be kept")
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
		helpers.assert_nil(state.files[result.staged.path])
	end)

	helpers.it("(appimage-update-swap) a refused rename keeps the old file, drops the backup link and the stage", function()
		local updater, state = build({ rename_fails = true })
		local result = stage(updater, state)
		local installed, detail = updater.commit(result.staged)
		helpers.assert_eq(installed, false)
		helpers.assert_contains(detail, "could not be replaced")
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
		helpers.assert_nil(state.files[IMAGE .. ".old"], "a failed swap leaves no backup beside the intact file")
		helpers.assert_nil(state.files[result.staged.path])
	end)

	helpers.it("(appimage-update-swap) commit without a staged file is refused", function()
		local updater = build()
		local installed = updater.commit(nil)
		helpers.assert_eq(installed, false)
	end)

	helpers.it("(appimage-update-swap) discard removes the stage nobody installs", function()
		local updater, state = build()
		local result = stage(updater, state)
		updater.discard(result.staged)
		helpers.assert_nil(state.files[result.staged.path])
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
	end)
end)

helpers.describe("updater (linux): cancelling an AppImage download", function()
	helpers.it("(appimage-update-cancel) removes the partial file and never calls the callback", function()
		local updater, state = build({ hold_download = true })
		local result = stage(updater, state)
		helpers.assert_true(result.started)
		helpers.assert_true(updater.cancel())
		helpers.assert_nil(result.called)
		for path in pairs(state.files) do helpers.assert_nil(path:match("%.part$"), "no partial is left: " .. path) end
		helpers.assert_eq(updater.cancel(), false, "nothing runs any more")
		-- The transport answering later is ignored, and a new staging may start.
		state.finish_download()
		helpers.assert_nil(result.called)
		local again = stage(updater, state)
		helpers.assert_true(again.started, "a cancelled staging frees the updater")
	end)
end)

helpers.describe("updater (linux): the AppImage download progress", function()
	helpers.it("(appimage-update-progress) reports the bytes written so far and stops its timer when the download ends", function()
		local updater, state = build({ hold_download = true })
		local seen = {}
		updater.stage(state.release, IMAGE, function() end, function(bytes) seen[#seen + 1] = bytes end)
		helpers.assert_eq(#state.timer.ticks, 1, "one poll timer runs during the download")
		state.timer.ticks[1]()
		helpers.assert_eq(seen, { #NEW_IMAGE })
		state.finish_download()
		helpers.assert_true(state.timer.cancelled[1] == 1, "the timer ends with the download")
	end)

	helpers.it("(appimage-update-progress) a cancel stops the poll, and no caller asking for progress means no timer", function()
		local updater, state = build({ hold_download = true })
		updater.stage(state.release, IMAGE, function() end, function() end)
		updater.cancel()
		helpers.assert_eq(state.timer.cancelled[1], 1)
		local quiet, quiet_state = build({ hold_download = true })
		quiet.stage(quiet_state.release, IMAGE, function() end)
		helpers.assert_eq(#quiet_state.timer.ticks, 0)
	end)
end)
