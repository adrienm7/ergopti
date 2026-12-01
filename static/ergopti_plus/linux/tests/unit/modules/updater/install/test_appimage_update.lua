--- tests/unit/modules/updater/install/test_appimage_update.lua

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
local AppImageUpdate = helpers.load_module("modules.updater.appimage_update")

local IMAGE = "/home/user/Apps/ErgoptiPlus-x86_64.AppImage"
local DIRECTORY = "/home/user/Apps"
local DOWNLOAD_URL = "https://example.invalid/releases/download/v9/ErgoptiPlus-x86_64.AppImage"
local CHECKSUM_URL = DOWNLOAD_URL .. ".sha256"
local SIGNATURE_URL = DOWNLOAD_URL .. ".sig"
-- ELF magic, seven filler bytes, then the AppImage type 2 marker at offset 8.
local NEW_IMAGE = "\127ELF\2\1\1\0AI\2payload-new"
local OLD_IMAGE = "\127ELF\2\1\1\0AI\2payload-old"

--- A stand-in digest: lowercase hex of the content, so the comparison is exact.
local function sha(content)
	return (content:gsub(".", function(char) return string.format("%02x", char:byte()) end))
end

local silent = { info = function() end, warn = function() end, error = function() end, success = function() end }

--- Builds an updater over a fake file system and transport.
--- @param opts table|nil { served, writable, link_fails, signature_ok, files }
local function build(opts)
	opts = opts or {}
	local state = { files = {}, calls = {}, next_ino = 100, writable = { [DIRECTORY] = true, [IMAGE] = true },
		downloads = 0, discarded = {} }
	if opts.writable ~= nil then state.writable = opts.writable end
	local function add(path, content, mode)
		state.next_ino = state.next_ino + 1
		state.files[path] = { content = content, ino = state.next_ino, dev = 1, mode = mode or 33261 } -- 0100755
	end
	add(IMAGE, OLD_IMAGE)
	state.served = opts.served or {
		[CHECKSUM_URL] = sha(NEW_IMAGE), [DOWNLOAD_URL] = NEW_IMAGE, [SIGNATURE_URL] = "signature-ok" }
	local fds = {}
	local fs = {
		stat = function(path)
			local file = state.files[path]
			if file then return { type = "file", size = #file.content, dev = file.dev, ino = file.ino, mode = file.mode } end
			if path == DIRECTORY then return { type = "directory", size = 0, dev = 1, ino = 1, mode = 16877 } end
			return nil, "ENOENT", "ENOENT"
		end,
		realpath = function(path) return opts.realpath and opts.realpath[path] or path end,
		access = function(path, mode) state.calls[#state.calls + 1] = "access " .. path .. " " .. mode
			return state.writable[path] == true end,
		open = function(path)
			if not state.files[path] and path ~= DIRECTORY then return nil end
			fds[#fds + 1] = path
			return #fds
		end,
		read = function(fd, size, offset)
			local file = state.files[fds[fd]]
			return file and file.content:sub(offset + 1, offset + size) or nil
		end,
		fsync = function(fd) state.calls[#state.calls + 1] = "fsync " .. fds[fd]; return true end,
		close = function() return true end,
		chmod = function(path, mode) state.files[path].mode = mode; return true end,
		rename = function(from, to)
			if opts.rename_fails then return nil, "EXDEV: cross-device link" end
			state.files[to] = state.files[from]; state.files[from] = nil
			state.calls[#state.calls + 1] = "rename " .. from .. " " .. to
			return true
		end,
		link = function(from, to)
			if opts.link_fails then return nil, "EPERM: operation not permitted" end
			if state.files[to] then return nil, "EEXIST", "EEXIST" end
			state.files[to] = state.files[from]
			return true
		end,
		unlink = function(path)
			if not state.files[path] then return nil, "ENOENT: no such file", "ENOENT" end
			state.files[path] = nil
			return true
		end,
		lstat = function(path)
			local file = state.files[path]
			if not file then return nil, "ENOENT", "ENOENT" end
			return { type = "file", size = #file.content, dev = file.dev, ino = file.ino, mode = file.mode }
		end,
	}
	local pending
	local http = {
		get = function(url, _, options, callback)
			state.calls[#state.calls + 1] = "get " .. url
			assert(options.https_only == true, "the transfer is https only")
			local body = state.served[url]
			callback(body and { ok = true, status = 200, body = body } or { ok = false, status = 404, error = "HTTP 404" })
			return true
		end,
		download = function(url, _, destination, options, callback)
			state.calls[#state.calls + 1] = "download " .. url
			assert(options.https_only == true and type(options.max_download_bytes) == "number")
			state.downloads = state.downloads + 1
			local body = state.served[url]
			if body == nil then callback({ ok = false, status = 404, error = "HTTP 404" }); return true end
			state.next_ino = state.next_ino + 1
			state.files[destination] = { content = body, ino = state.next_ino, dev = 1, mode = 33024 } -- 0100600
			if opts.hold_download then pending = callback; return true end
			callback({ ok = true, status = 200 })
			return true
		end,
		cancel = function() state.calls[#state.calls + 1] = "http.cancel"; return true end,
	}
	local digest = {
		sha256 = function(path, _, callback)
			callback(sha(state.files[path].content))
			return true
		end,
		cancel = function() return true end,
	}
	local gate = { max_body_bytes = 4096, decide = function(asset, text, fetch_error, required)
		state.decided = { asset = asset, text = text, fetch_error = fetch_error, required = required }
		if opts.signature_refused then return false, "update signature refused: mismatch" end
		return true
	end }
	state.timer = { ticks = {}, cancelled = {} }
	function state.timer.every(_, fn) state.timer.ticks[#state.timer.ticks + 1] = fn; return #state.timer.ticks end
	function state.timer.cancel(handle) state.timer.cancelled[handle] = true end
	local updater = AppImageUpdate.new({
		http = http, digest = digest, gate = gate, fs = fs, logger = silent,
		parse_checksum = function(body)
			if not body:match("^%x+$") then return nil, "checksum record does not bind the canonical AppImage" end
			return body, nil
		end,
		asset_name = "ErgoptiPlus-x86_64.AppImage", owner = "updater.appimage", headers = {},
		timeouts = { checksum_ms = 1, download_ms = 1, hash_ms = 1 }, max_download_bytes = 1048576,
		pid = 4242, timer = state.timer,
	})
	state.release = { tag = "v9", download_url = DOWNLOAD_URL, checksum_url = CHECKSUM_URL,
		signature_url = opts.no_signature and nil or SIGNATURE_URL }
	state.finish_download = function() local callback = pending; pending = nil; callback({ ok = true, status = 200 }) end
	return updater, state
end

--- Runs stage() and returns what it delivered.
local function stage(updater, state)
	local result = {}
	local started = updater.stage(state.release, IMAGE, function(staged, err, failed_stage)
		result.staged, result.err, result.stage = staged, err, failed_stage
		result.called = (result.called or 0) + 1
	end)
	result.started = started
	return result
end

helpers.describe("updater (linux): the AppImage replaces its own file", function()
	helpers.it("(appimage-update-swap) stages, verifies and swaps atomically, keeping the previous file", function()
		local updater, state = build()
		local result = stage(updater, state)
		helpers.assert_true(result.started)
		helpers.assert_eq(result.called, 1)
		helpers.assert_type(result.staged, "table", tostring(result.err))
		helpers.assert_eq(result.staged.path, DIRECTORY .. "/.ErgoptiPlus-x86_64.AppImage.4242.ergopti-update.part",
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
		helpers.assert_nil(state.files[DIRECTORY .. "/.ErgoptiPlus-x86_64.AppImage.4242.ergopti-update.part"])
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
		helpers.assert_true(state.timer.cancelled[1], "the timer ends with the download")
	end)

	helpers.it("(appimage-update-progress) a cancel stops the poll, and no caller asking for progress means no timer", function()
		local updater, state = build({ hold_download = true })
		updater.stage(state.release, IMAGE, function() end, function() end)
		updater.cancel()
		helpers.assert_true(state.timer.cancelled[1])
		local quiet, quiet_state = build({ hold_download = true })
		quiet.stage(quiet_state.release, IMAGE, function() end)
		helpers.assert_eq(#quiet_state.timer.ticks, 0)
	end)
end)
