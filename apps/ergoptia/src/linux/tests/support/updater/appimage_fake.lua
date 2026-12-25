--- tests/support/updater/appimage_fake.lua

--- ==============================================================================
--- MODULE: AppImage Update Fixture
--- DESCRIPTION:
--- The AppImage updater over an in-memory file system and transport. The fake
--- refuses what the native calls refuse (an open mode, a descriptor that was
--- never opened) and records every request, log line and open descriptor.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppImageUpdate = helpers.load_module("updater.engine.appimage_update")

local M = {}

local IMAGE = "/home/user/Apps/Ergoptia-x86_64.AppImage"
local DIRECTORY = "/home/user/Apps"
local DOWNLOAD_URL = "https://example.invalid/releases/download/v9/Ergoptia-x86_64.AppImage"
local CHECKSUM_URL = DOWNLOAD_URL .. ".sha256"
local SIGNATURE_URL = DOWNLOAD_URL .. ".sig"
-- ELF magic, seven filler bytes, then the AppImage type 2 marker at offset 8.
local NEW_IMAGE = "\127ELF\2\1\1\0AI\2payload-new"
local OLD_IMAGE = "\127ELF\2\1\1\0AI\2payload-old"

--- A stand-in digest: lowercase hex of the content, so the comparison is exact.
local function sha(content)
	return (content:gsub(".", function(char) return string.format("%02x", char:byte()) end))
end

local function recorder(state)
	local logger = {}
	for _, level in ipairs({ "info", "warn", "error", "success" }) do
		logger[level] = function(tag, format, ...)
			state.logs[#state.logs + 1] = level .. " " .. tag .. " " .. string.format(format, ...)
		end
	end
	return logger
end

--- Builds an updater over a fake file system and transport.
--- @param opts table|nil { served, writable, link_fails, signature_ok, files }
--- The in-memory file system, over the files of one state.
local function fake_fs(state, opts)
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
		open = function(path, mode)
			assert(mode == "r" or mode == "r+", "unknown open mode " .. tostring(mode))
			if not state.files[path] and path ~= DIRECTORY then return nil end
			fds[#fds + 1] = path
			state.open[#fds] = path
			return #fds
		end,
		read = function(fd, size, offset)
			assert(state.open[fd], "read of a descriptor that is not open")
			local file = state.files[fds[fd]]
			return file and file.content:sub(offset + 1, offset + size) or nil
		end,
		fsync = function(fd)
			assert(state.open[fd], "fsync of a descriptor that is not open")
			state.calls[#state.calls + 1] = "fsync " .. fds[fd]
			return true
		end,
		close = function(fd)
			assert(state.open[fd], "close of a descriptor that is not open")
			state.open[fd] = nil
			return true
		end,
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
	return fs
end

--- The transport and the digest; a held download answers on finish_download().
local function fake_network(state, opts)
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
	state.finish_download = function() local callback = pending; pending = nil; callback({ ok = true, status = 200 }) end
	return http, digest, gate
end

function M.build(opts)
	opts = opts or {}
	local state = { files = {}, calls = {}, next_ino = 100, writable = { [DIRECTORY] = true, [IMAGE] = true },
		downloads = 0, discarded = {}, logs = {}, open = {} }
	if opts.writable ~= nil then state.writable = opts.writable end
	local function add(path, content, mode)
		state.next_ino = state.next_ino + 1
		state.files[path] = { content = content, ino = state.next_ino, dev = 1, mode = mode or 33261 } -- 0100755
	end
	add(IMAGE, OLD_IMAGE)
	state.served = opts.served or {
		[CHECKSUM_URL] = sha(NEW_IMAGE), [DOWNLOAD_URL] = NEW_IMAGE, [SIGNATURE_URL] = "signature-ok" }
	local fs = fake_fs(state, opts)
	local http, digest, gate = fake_network(state, opts)
	state.timer = { ticks = {}, cancelled = {} }
	function state.timer.every(seconds, fn)
		state.timer.seconds = seconds
		state.timer.ticks[#state.timer.ticks + 1] = fn
		return #state.timer.ticks
	end
	function state.timer.cancel(handle)
		state.timer.cancelled[handle] = (state.timer.cancelled[handle] or 0) + 1
	end
	state.deps = {
		http = http, digest = digest, gate = gate, fs = fs, logger = recorder(state),
		parse_checksum = function(body)
			if not body:match("^%x+$") then return nil, "checksum record does not bind the canonical AppImage" end
			return body, nil
		end,
		asset_name = "Ergoptia-x86_64.AppImage", owner = "updater.appimage", headers = {},
		timeouts = { checksum_ms = 1, download_ms = 1, hash_ms = 1 }, max_download_bytes = 1048576,
		pid = 4242, timer = state.timer,
	}
	state.fs, state.http, state.digest, state.gate = fs, http, digest, gate
	local updater = AppImageUpdate.new(state.deps)
	state.release = { tag = "v9", download_url = DOWNLOAD_URL, checksum_url = CHECKSUM_URL,
		signature_url = opts.no_signature and nil or SIGNATURE_URL }
	return updater, state
end

--- Runs stage() and returns what it delivered.
function M.stage(updater, state)
	local result = {}
	local started = updater.stage(state.release, IMAGE, function(staged, err, failed_stage)
		result.staged, result.err, result.stage = staged, err, failed_stage
		result.called = (result.called or 0) + 1
	end)
	result.started = started
	return result
end

M.IMAGE, M.DIRECTORY, M.DOWNLOAD_URL, M.CHECKSUM_URL = IMAGE, DIRECTORY, DOWNLOAD_URL, CHECKSUM_URL
M.SIGNATURE_URL, M.NEW_IMAGE, M.OLD_IMAGE, M.sha = SIGNATURE_URL, NEW_IMAGE, OLD_IMAGE, sha
M.Module = AppImageUpdate

return M
