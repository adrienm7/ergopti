--- tests/unit/updater/engine/install/test_appimage_update_edges.lua

--- ==============================================================================
--- MODULE: AppImage Self-Update Failure Words
--- DESCRIPTION:
--- Each way the replacement of the user's AppImage can fail answers once, in
--- words and with its step, leaves the user's file as it was and keeps no
--- partial file, descriptor or timer behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Fake = require("tests.support.updater.appimage_fake")

local IMAGE, DIRECTORY, DOWNLOAD_URL, CHECKSUM_URL = Fake.IMAGE, Fake.DIRECTORY, Fake.DOWNLOAD_URL, Fake.CHECKSUM_URL
local SIGNATURE_URL, NEW_IMAGE, OLD_IMAGE, sha = Fake.SIGNATURE_URL, Fake.NEW_IMAGE, Fake.OLD_IMAGE, Fake.sha

--- Stages over a fake after change(state) broke one collaborator.
local function broken(change, opts)
	local updater, state = Fake.build(opts)
	change(state, updater)
	return Fake.stage(updater, state), state, updater
end

local function refused(result, state, message, step)
	helpers.assert_eq(result.called, 1, message)
	helpers.assert_nil(result.staged, message)
	helpers.assert_eq({ result.err, result.stage }, { message, step })
	helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
	helpers.assert_eq(state.open, {}, "no descriptor stays open")
	for path in pairs(state.files) do helpers.assert_nil(path:match("%.part$"), "a partial is left: " .. path) end
end

--- Answers the request for url with result, leaving the other requests alone.
local function answer(method, url, result)
	return function(state)
		local real = state.http[method]
		state.http[method] = function(asked, ...)
			if asked ~= url then return real(asked, ...) end
			local arguments = { ... }
			arguments[#arguments](result)
			return true
		end
	end
end

local function not_sent(method, url)
	return function(state)
		local real = state.http[method]
		state.http[method] = function(asked, ...)
			if asked == url then return false end
			return real(asked, ...)
		end
	end
end

helpers.describe("AppImage update construction and request", function()
	helpers.it("(appimage-deps) every collaborator is required", function()
		local _, state = Fake.build()
		for _, name in ipairs({ "http", "digest", "gate", "fs", "parse_checksum", "asset_name", "owner",
			"timeouts", "max_download_bytes", "pid", "logger" }) do
			local deps = {}
			for key, value in pairs(state.deps) do deps[key] = value end
			deps[name] = nil
			local ok, reason = pcall(Fake.Module.new, deps)
			helpers.assert_eq(ok, false, name)
			helpers.assert_contains(reason, "appimage_update: bad dependencies")
		end
		helpers.assert_eq(pcall(Fake.Module.new, nil), false)
	end)

	helpers.it("(appimage-request) a release without its addresses asks for nothing", function()
		local fields = { "tag", "download_url", "checksum_url" }
		local cases = { false }
		for _, field in ipairs(fields) do
			cases[#cases + 1] = { field, nil }
			if field ~= "tag" then cases[#cases + 1] = { field, "" } end
		end
		for _, case in ipairs(cases) do
			local result, state = broken(function(state)
				if case then state.release[case[1]] = case[2] else state.release = nil end
			end)
			helpers.assert_eq(result.started, false)
			refused(result, state, "authenticated release unavailable", "download")
			helpers.assert_eq(state.calls, {})
		end
		local updater, state = Fake.build()
		helpers.assert_eq(updater.stage(state.release, IMAGE, nil), false)
		helpers.assert_eq(state.calls, {})
		local result, unwritable = broken(function() end, { writable = {} })
		refused(result, unwritable, "the AppImage cannot be replaced: folder_not_writable", "download")
	end)

	helpers.it("(appimage-request) each request is bounded and follows the release's redirects", function()
		local function options_of(change)
			local updater, state = Fake.build()
			local seen = {}
			local real = state.http.get
			state.http.get = function(url, headers, options, callback)
				seen[url] = options
				return real(url, headers, options, callback)
			end
			if change then change(state) end
			Fake.stage(updater, state)
			return seen
		end
		local seen = options_of()
		helpers.assert_eq(seen[CHECKSUM_URL].max_body_bytes, 4096)
		helpers.assert_eq(seen[CHECKSUM_URL].follow_redirects, true)
		helpers.assert_eq(seen[SIGNATURE_URL].follow_redirects, true)
		helpers.assert_eq(seen[SIGNATURE_URL].https_only, true)
		helpers.assert_eq(options_of(function(state) state.deps.max_checksum_bytes = 9 end)[CHECKSUM_URL].max_body_bytes, 9)
	end)
end)

helpers.describe("AppImage update transfer failures", function()
	helpers.it("(appimage-checksum) a checksum that cannot be had stops everything", function()
		for _, case in ipairs({
			{ answer("get", CHECKSUM_URL, nil), "checksum request failed", "download" },
			{ answer("get", CHECKSUM_URL, false), "checksum request failed", "download" },
			{ answer("get", CHECKSUM_URL, { ok = false }), "checksum request failed", "download" },
			{ answer("get", CHECKSUM_URL, { ok = false, error = "HTTP 500" }), "HTTP 500", "download" },
			{ not_sent("get", CHECKSUM_URL), "the checksum request was not dispatched", "download" },
			{ function(state) state.deps.parse_checksum = function() return nil end end,
				"checksum record refused", "verify" },
		}) do
			local updater, state = Fake.build()
			case[1](state)
			updater = Fake.Module.new(state.deps)
			local result = Fake.stage(updater, state)
			refused(result, state, case[2], case[3])
			helpers.assert_eq(state.downloads, 0)
		end
	end)

	helpers.it("(appimage-download) a download that does not arrive is named", function()
		for _, case in ipairs({
			{ answer("download", DOWNLOAD_URL, nil), "AppImage request failed" },
			{ answer("download", DOWNLOAD_URL, false), "AppImage request failed" },
			{ answer("download", DOWNLOAD_URL, { ok = false }), "AppImage request failed" },
			{ answer("download", DOWNLOAD_URL, { ok = false, error = "HTTP 500" }), "HTTP 500" },
			{ not_sent("download", DOWNLOAD_URL), "the AppImage request was not dispatched" },
			{ answer("download", DOWNLOAD_URL, { ok = true }), "the downloaded AppImage is absent" },
		}) do
			local result, state = broken(case[1])
			refused(result, state, case[2], "download")
		end
		local result, state = broken(function(state)
			local real = state.fs.stat
			state.fs.stat = function(path)
				if path:match("%.part$") then return { type = "directory", size = 1 } end
				return real(path)
			end
		end)
		refused(result, state, "the downloaded AppImage is absent", "download")
	end)

	helpers.it("(appimage-signature) what the signature request gave is what the gate decides on", function()
		local function gate_saw(change)
			local result, state = broken(change)
			helpers.assert_true(result.staged ~= nil, tostring(result.err))
			return { state.decided.text, state.decided.fetch_error }
		end
		helpers.assert_eq(gate_saw(answer("get", SIGNATURE_URL, nil)), { nil, "signature request failed" })
		helpers.assert_eq(gate_saw(answer("get", SIGNATURE_URL, false)), { nil, "signature request failed" })
		helpers.assert_eq(gate_saw(answer("get", SIGNATURE_URL, { ok = true })), { nil, "signature request failed" })
		helpers.assert_eq(gate_saw(not_sent("get", SIGNATURE_URL)), { nil, "signature request was not dispatched" })
		for _, address in ipairs({ "none", "" }) do
			local asked = gate_saw(function(state)
				state.release.signature_url = address == "" and "" or nil
				local real = state.http.get
				state.http.get = function(url, ...)
					helpers.assert_eq(url, CHECKSUM_URL)
					return real(url, ...)
				end
			end)
			helpers.assert_eq(asked, {}, address)
		end
	end)
end)

helpers.describe("AppImage update verification failures", function()
	helpers.it("(appimage-verify) each local check that fails is named with its step", function()
		local function digest(value, reason, started)
			return function(state)
				state.digest.sha256 = function(_, _, callback)
					if started == false then return false end
					callback(value, reason)
					return true
				end
			end
		end
		local function fs(name, replacement)
			return function(state)
				local real = state.fs[name]
				state.fs[name] = function(...) return replacement(real, ...) end
			end
		end
		for _, case in ipairs({
			{ digest(nil, "disk error"), "disk error", "verify" },
			{ digest(nil, nil), "the digest failed", "verify" },
			{ digest(nil, nil, false), "the AppImage digest could not start", "verify" },
			{ function(state) state.gate.decide = function() return false end end,
				"update signature refused", "signature" },
			{ fs("chmod", function() return nil end), "the staged AppImage could not be made executable", "verify" },
			{ fs("fsync", function() return nil end), "the staged AppImage could not be flushed", "verify" },
			{ fs("open", function(real, path, mode, perms)
				if mode == "r+" then return nil end
				return real(path, mode, perms)
			end), "the staged AppImage could not be flushed", "verify" },
			{ fs("open", function() return nil end), "the verified file is not an AppImage", "verify" },
			{ fs("read", function() return nil end), "the verified file is not an AppImage", "verify" },
		}) do
			local result, state = broken(case[1])
			refused(result, state, case[2], case[3])
		end
	end)

	helpers.it("(appimage-magic) both the ELF magic and the AppImage marker are required", function()
		for _, content in ipairs({ "\127ELX\2\1\1\0AI\2x", "\127ELF\2\1\1\0XX\2x", "\127ELF" }) do
			local result, state = broken(function() end,
				{ served = { [CHECKSUM_URL] = sha(content), [DOWNLOAD_URL] = content } })
			refused(result, state, "the verified file is not an AppImage", "verify")
		end
	end)

	helpers.it("(appimage-mode) a write-only file becomes one its owner can run", function()
		local updater, state = Fake.build()
		state.files[IMAGE].mode = 32896 -- 0100200
		local result = Fake.stage(updater, state)
		helpers.assert_eq(state.files[result.staged.path].mode % 4096, 192 --[[ 0300 ]])
		helpers.assert_eq(state.open, {})
	end)
end)

--- Holds the request named by step until release() is called.
local function held(state, step)
	local release
	if step == "digest" then
		state.digest.sha256 = function(_, _, callback)
			release = function() callback(sha(NEW_IMAGE)) end
			return true
		end
	else
		local method = step == DOWNLOAD_URL and "download" or "get"
		local real = state.http[method]
		state.http[method] = function(url, ...)
			if url ~= step then return real(url, ...) end
			local arguments = { ... }
			release = function() real(url, unpack(arguments)) end
			return true
		end
	end
	return function() release() end
end

helpers.describe("AppImage update cancellation at every step", function()
	helpers.it("(appimage-cancel) an answer that comes after a cancel starts nothing", function()
		for _, step in ipairs({ CHECKSUM_URL, SIGNATURE_URL, DOWNLOAD_URL, "digest" }) do
			local updater, state = Fake.build()
			local worked = {}
			local digest, decide = state.digest.sha256, state.gate.decide
			state.digest.sha256 = function(...) worked[#worked + 1] = "digest" return digest(...) end
			state.gate.decide = function(...) worked[#worked + 1] = "gate" return decide(...) end
			local release = held(state, step)
			local result = Fake.stage(updater, state)
			local cancelled = {}
			state.http.cancel = function(owner) cancelled[#cancelled + 1] = "http " .. owner end
			state.digest.cancel = function(owner) cancelled[#cancelled + 1] = "digest " .. owner end
			helpers.assert_eq(updater.cancel(), true)
			helpers.assert_eq(cancelled, { "http updater.appimage", "digest updater.appimage" })
			local calls, done = #state.calls, #worked
			-- The held request itself is recorded once; nothing may follow it.
			release()
			helpers.assert_nil(result.called, step)
			helpers.assert_eq(#worked, done, step .. ": nothing is verified any more")
			helpers.assert_eq(#state.calls, calls + (step == "digest" and 0 or 1), step)
		end
	end)

	helpers.it("(appimage-answer-once) a request answered and then refused reports once", function()
		local result, state = broken(function(state)
			state.http.get = function(_, _, _, callback) callback({ ok = false, error = "first" }); return false end
		end)
		refused(result, state, "first", "download")
	end)

	helpers.it("(appimage-answer-once) a signature answered and then refused downloads once", function()
		local result, state = broken(function(state)
			local real = state.http.get
			state.http.get = function(url, ...)
				local answered = real(url, ...)
				if url == SIGNATURE_URL then return false end
				return answered
			end
		end)
		helpers.assert_eq(result.called, 1)
		helpers.assert_eq(state.downloads, 1)
	end)

	helpers.it("(appimage-again) a finished staging leaves the updater free", function()
		local updater, state = Fake.build()
		helpers.assert_true(Fake.stage(updater, state).staged ~= nil)
		helpers.assert_true(Fake.stage(updater, state).staged ~= nil)
	end)
end)

helpers.describe("AppImage update progress timer", function()
	helpers.it("(appimage-progress) the poll stops once, when the download ends", function()
		local updater, state = Fake.build()
		local release = held(state, "digest")
		updater.stage(state.release, IMAGE, function() end, function() end)
		helpers.assert_eq(state.timer.seconds, Fake.Module.PROGRESS_INTERVAL_SEC)
		helpers.assert_true(state.timer.seconds > 0)
		helpers.assert_eq(state.timer.cancelled[1], 1, "stopped before the digest is computed")
		release()
		helpers.assert_eq(state.timer.cancelled[1], 1)
	end)

	helpers.it("(appimage-progress) a request that was not sent stops the poll too", function()
		local updater, state = Fake.build()
		not_sent("download", DOWNLOAD_URL)(state)
		updater.stage(state.release, IMAGE, function() end, function() end)
		helpers.assert_eq(state.timer.cancelled[1], 1)
	end)

	helpers.it("(appimage-progress) nothing is reported while there is no file yet", function()
		local updater, state = Fake.build()
		held(state, DOWNLOAD_URL)
		local seen = 0
		updater.stage(state.release, IMAGE, function() end, function() seen = seen + 1 end)
		state.timer.ticks[1]()
		state.fs.stat = function() return { type = "directory", size = 1 } end
		state.timer.ticks[1]()
		helpers.assert_eq(seen, 0)
	end)
end)

helpers.describe("AppImage target and staged file", function()
	helpers.it("(appimage-refusal-words) every refusal names a sentence the user can read", function()
		local handle = assert(io.open(helpers.driver_root() .. "/../common/core/i18n/data/locales/en.json", "rb"))
		local texts = Json.decode(handle:read("*a"))
		handle:close()
		for reason, key in pairs(Fake.Module.REFUSAL_KEYS) do
			local node = texts
			local parts = 0
			for part in key:gmatch("[^.]+") do
				parts = parts + 1
				node = type(node) == "table" and node[part] or nil
			end
			helpers.assert_true(parts > 0, reason .. " has a key")
			node = node or texts[key]
			helpers.assert_true(type(node) == "string" and node ~= "", reason .. " " .. key)
		end
	end)

	helpers.it("(appimage-target) the file and its folder must both be writable", function()
		local updater, state = Fake.build()
		updater.refusal(IMAGE)
		helpers.assert_eq(state.calls, { "access " .. DIRECTORY .. " W", "access " .. IMAGE .. " W" })
		state.fs.realpath = function() return nil end
		helpers.assert_eq({ updater.refusal(IMAGE) }, { nil, "no_image" })
	end)

	helpers.it("(appimage-target) a file at the root lives in the root folder", function()
		local updater, state = Fake.build()
		state.files["/app.AppImage"] = { content = OLD_IMAGE, ino = 5, dev = 1, mode = 33261 }
		state.writable["/"], state.writable["/app.AppImage"] = true, true
		helpers.assert_eq(assert(updater.refusal("/app.AppImage")).directory, "/")
	end)

	helpers.it("(appimage-discard) a failed removal is logged, an absent file is not", function()
		local updater, state = Fake.build()
		local unlinked = 0
		updater.discard(nil)
		for _, staged in ipairs({ "x", 3, {}, { path = 3 } }) do
			state.fs.unlink = function() unlinked = unlinked + 1 return true end
			updater.discard(staged)
		end
		helpers.assert_eq(unlinked, 0)
		updater.discard({ path = "/p" })
		state.fs.unlink = function() return nil, "ENOENT: gone", "ENOENT" end
		updater.discard({ path = "/p" })
		helpers.assert_eq(state.logs, {})
		state.fs.unlink = function() return nil, "EPERM: denied", "EPERM" end
		updater.discard({ path = "/p" })
		helpers.assert_eq(state.logs,
			{ "warn updater.engine.appimage_update The staged AppImage /p could not be removed: EPERM: denied." })
	end)
end)

helpers.describe("AppImage swap refusals", function()
	--- Commits a good stage after change(state, staged), expecting a refusal.
	local function swap(change, message)
		local updater, state = Fake.build()
		local staged = assert(Fake.stage(updater, state).staged)
		change(state, staged)
		local installed, detail = updater.commit(staged)
		helpers.assert_eq(installed, false, message)
		helpers.assert_eq(detail, message)
		helpers.assert_eq(state.files[IMAGE].content, OLD_IMAGE)
		helpers.assert_nil(state.files[staged.path], message)
	end

	local function lstat_with(key, value)
		return function(state)
			local real = state.fs.lstat
			state.fs.lstat = function(path)
				local info = real(path)
				info[key] = value
				return info
			end
		end
	end

	helpers.it("(appimage-swap) only the very file the update was staged for is replaced", function()
		local changed = "the AppImage file changed while the update was staged"
		swap(lstat_with("type", "link"), changed)
		swap(lstat_with("dev", 2), changed)
		swap(function(state) state.fs.lstat = function() return nil end end, changed)
		local staged_changed = "the staged AppImage changed before the swap"
		swap(function(state, staged) state.files[staged.path].content = "cut" end, staged_changed)
		swap(function(state) state.fs.stat = function() return nil end end, staged_changed)
		swap(function(state, staged)
			state.fs.stat = function() return { type = "directory", size = staged.size } end
		end, staged_changed)
		swap(function(state)
			state.fs.unlink = function(path)
				if path == IMAGE .. ".old" then return nil, "EPERM: denied", "EPERM" end
				state.files[path] = nil
				return true
			end
		end, "the previous backup " .. IMAGE .. ".old could not be replaced: EPERM: denied")
	end)

	helpers.it("(appimage-swap) nothing staged is nothing to install", function()
		local updater = Fake.build()
		for _, staged in ipairs({ "x", {}, { path = "/p" }, { target = {} }, { path = "/p", target = "t" } }) do
			helpers.assert_eq({ updater.commit(staged) }, { false, "no staged AppImage" })
		end
	end)

	helpers.it("(appimage-swap) the folder is flushed and closed after the swap", function()
		local updater, state = Fake.build()
		local staged = assert(Fake.stage(updater, state).staged)
		helpers.assert_eq(updater.commit(staged), true)
		helpers.assert_eq(state.calls[#state.calls], "fsync " .. DIRECTORY)
		helpers.assert_eq(state.open, {})
	end)

	helpers.it("(appimage-swap) a folder that cannot be opened does not undo the swap", function()
		local updater, state = Fake.build()
		local staged = assert(Fake.stage(updater, state).staged)
		state.fs.open = function() return nil end
		helpers.assert_eq(updater.commit(staged), true)
		helpers.assert_eq(state.files[IMAGE].content, NEW_IMAGE)
		helpers.assert_eq(state.logs, { "success updater.engine.appimage_update AppImage " .. IMAGE
			.. " replaced by v9 (the previous file stays as " .. IMAGE .. ".old)." })
	end)
end)
