--- updater/engine/appimage_update.lua

--- ==============================================================================
--- MODULE: AppImage Self-Update (Linux)
--- DESCRIPTION:
--- Replaces the AppImage file the user runs with the AppImage asset of a newer
--- release (maintainer decision of 2026-11-26). The AppImage's own mounted
--- AppDir is read-only and disappears with the process, so the update is not a
--- tree swap: it is one file, verified and renamed over the file $APPIMAGE
--- names.
---
--- FEATURES & RATIONALE:
--- 1. Same verification owners as the tarball: the release's published SHA-256
---    (a record binding the AppImage asset's name) and the detached signature
---    through the signature gate, which takes the asset's exact size and
---    digest. A file that fails either is deleted and never replaces anything.
--- 2. The download is staged beside the target, in the folder the user chose
---    for the AppImage: rename(2) replaces a file atomically only inside one
---    file system, so a stage in the daemon's cache could not be installed
---    without a copy that a crash would leave half written. The stage is a
---    hidden sibling named after this process and removed on every failure.
--- 3. Write outside the daemon's folders only here: the folder must be
---    writable by the user (checked before any byte is downloaded, so the
---    menu can say why it greys the row), the target must be the regular file
---    the update was staged for (its device and inode are captured at staging
---    and compared at the swap), and the staged file must look like an
---    AppImage (ELF header and the type 2 marker) before it replaces the old.
--- 4. The previous file is kept as a hard link, <file>.old, taken before the
---    swap: it costs no space until the swap and gives the user the way back
---    that the tarball install keeps with its <root>.old.
--- 5. Progress: curl writes the stage straight to its file and exposes no byte
---    count, so the size of that file is polled (deps.timer, every
---    PROGRESS_INTERVAL_SEC) and handed to the caller's on_progress.
--- 6. Every collaborator is injected, so the suite replays each refusal
---    without a network, a curl or a real AppImage.
--- ==============================================================================

local NativePath = require("core.fs.engine.native_path")
local Timings = require("core.timing.engine.timings")
local Identifiers = require("core.text._generated.identifiers")

local M = {}

-- The permission bits of the target are kept; the owner's execute bit is
-- forced so a download never produces a file that cannot start.
local PERMISSION_MASK = 4095          -- 07777
local OWNER_EXECUTE = 64              -- 0100
-- The ELF magic, then the AppImage type 2 marker at offset 8 ("AI" 0x02).
local ELF_MAGIC = "\127ELF"
local APPIMAGE_MARKER = "AI\2"
local APPIMAGE_MARKER_OFFSET = 8
local APPIMAGE_HEADER_BYTES = Timings.count("limits", "appimage_header_bytes")

-- How often the staged file's size is read while it downloads.
M.PROGRESS_INTERVAL_SEC = Timings.sec("adapters", "appimage_update_progress_poll_ms")

M.STAGE_PREFIX = "."
M.STAGE_SUFFIX = "." .. Identifiers.linux_stage.appimage_update_suffix
M.BACKUP_SUFFIX = ".old"

--- Why an AppImage installation cannot replace itself, as a locale key.
M.REFUSAL_KEYS = {
	folder_not_writable = "changelog_window.install_blocked_appimage_folder",
	no_release_asset = "changelog_window.install_blocked_appimage",
	no_image = "changelog_window.install_blocked_appimage",
	not_a_file = "changelog_window.install_blocked_appimage",
}

--- Builds the updater.
--- @param deps table {
---   http = { get(url, headers, options, callback), download(url, headers, destination, options, callback),
---            cancel(owner) },
---   digest = { sha256(path, options, callback), cancel(owner) },
---   gate = signature gate (decide, max_body_bytes),
---   parse_checksum = function(body) -> digest|nil, error|nil (binds the asset name),
---   fs = { stat, lstat, realpath, access, open, read, fsync, close, chmod, rename, link, unlink },
---   asset_name = string, owner = string, headers = table,
---   timeouts = { checksum_ms, download_ms, hash_ms }, max_download_bytes = number,
---   timer = { every(seconds, fn) -> handle, cancel(handle) } (optional: no progress without it),
---   pid = number, logger = { info, warn, error }, tag = string }
--- @return table updater { refusal, stage, commit, discard, cancel }
function M.new(deps)
	assert(type(deps) == "table" and type(deps.http) == "table" and type(deps.digest) == "table"
		and type(deps.gate) == "table" and type(deps.fs) == "table" and type(deps.parse_checksum) == "function"
		and type(deps.asset_name) == "string" and type(deps.owner) == "string"
		and type(deps.timeouts) == "table" and type(deps.max_download_bytes) == "number"
		and type(deps.pid) == "number" and type(deps.logger) == "table", "appimage_update: bad dependencies")
	local fs, Log, tag = deps.fs, deps.logger, deps.tag or "updater.engine.appimage_update"
	local updater = {}
	local active -- the one running staging: its cancel flag, stage_path and ticker

	local function stop_ticker(run)
		if run.ticker ~= nil and deps.timer then deps.timer.cancel(run.ticker) end
		run.ticker = nil
	end

	-- A file directly under the root has the empty string as its parent.
	local function dirname(path)
		local parent = NativePath.dirname(path)
		return (parent == nil or parent == "") and "/" or parent
	end

	--- The file the update replaces and why it cannot be, from the live file system.
	--- @param image string|nil The $APPIMAGE path the resolver named.
	--- @return table|nil target { path, directory, device, inode, mode, size }
	--- @return string|nil refusal A key of M.REFUSAL_KEYS.
	function updater.refusal(image)
		if type(image) ~= "string" or image:sub(1, 1) ~= "/" then return nil, "no_image" end
		local real = fs.realpath(image)
		if type(real) ~= "string" then return nil, "no_image" end
		local info = fs.stat(real)
		if type(info) ~= "table" or info.type ~= "file" then return nil, "not_a_file" end
		local directory = dirname(real)
		if fs.access(directory, "W") ~= true or fs.access(real, "W") ~= true then
			return nil, "folder_not_writable"
		end
		return { path = real, directory = directory, device = info.dev, inode = info.ino,
			mode = info.mode, size = info.size }
	end

	local function discard_path(path)
		if type(path) ~= "string" then return end
		local removed, err, name = fs.unlink(path)
		if not removed and name ~= "ENOENT" then
			Log.warn(tag, "The staged AppImage %s could not be removed: %s.", path, tostring(err))
		end
	end

	--- Removes a staged file the caller no longer installs.
	--- @param staged table|nil The record stage() delivered.
	function updater.discard(staged)
		if type(staged) == "table" then discard_path(staged.path) end
	end

	--- Cancels the running staging and removes its partial file.
	--- @return boolean cancelled Whether a staging was running.
	function updater.cancel()
		local run = active
		if not run then return false end
		run.cancelled = true
		stop_ticker(run)
		active = nil -- a late transport answer is ignored, and a new staging may start
		deps.http.cancel(deps.owner)
		deps.digest.cancel(deps.owner)
		discard_path(run.stage_path)
		return true
	end

	local function looks_like_appimage(path)
		local fd = fs.open(path, "r", 0)
		if not fd then return false end
		local header = fs.read(fd, APPIMAGE_HEADER_BYTES, 0)
		fs.close(fd)
		return type(header) == "string" and #header == APPIMAGE_HEADER_BYTES
			and header:sub(1, #ELF_MAGIC) == ELF_MAGIC
			and header:sub(APPIMAGE_MARKER_OFFSET + 1, APPIMAGE_MARKER_OFFSET + #APPIMAGE_MARKER) == APPIMAGE_MARKER
	end

	local function stage_mode(mode)
		local bits = mode % (PERMISSION_MASK + 1)
		if math.floor(bits / OWNER_EXECUTE) % 2 == 0 then bits = bits + OWNER_EXECUTE end
		return bits
	end

	--- Downloads, verifies and stages the release's AppImage beside the target.
	--- @param release table { tag, download_url, checksum_url, signature_url?, signature_required? }
	--- @param image string The $APPIMAGE path.
	--- @param callback function Receives staged|nil, error|nil, stage|nil ("download", "verify", "signature").
	--- @param on_progress function|nil Told the bytes of the stage written so far.
	--- @return boolean started
	function updater.stage(release, image, callback, on_progress)
		if type(callback) ~= "function" then return false end
		local function refuse(message, stage)
			callback(nil, message, stage or "download")
			return false
		end
		if active then return refuse("an AppImage update is already running") end
		if type(release) ~= "table" or type(release.tag) ~= "string" or type(release.download_url) ~= "string"
			or release.download_url == "" or type(release.checksum_url) ~= "string" or release.checksum_url == "" then
			return refuse("authenticated release unavailable")
		end
		local target, why = updater.refusal(image)
		if not target then return refuse("the AppImage cannot be replaced: " .. tostring(why)) end
		local run = { cancelled = false,
			stage_path = target.directory .. "/" .. M.STAGE_PREFIX .. NativePath.basename(target.path)
				.. "." .. string.format("%d", deps.pid) .. M.STAGE_SUFFIX }
		active = run
		local function finish(staged, message, stage)
			if active ~= run then return end
			stop_ticker(run)
			active = nil
			if staged == nil then discard_path(run.stage_path) end
			callback(staged, message, stage)
		end
		local function alive()
			return active == run and not run.cancelled
		end
		local function fail(message, stage)
			if active ~= run then return end
			finish(nil, message, stage)
		end

		local function verify_download(expected, signature_text, signature_error)
			if not alive() then return end
			local info = fs.stat(run.stage_path)
			if type(info) ~= "table" or info.type ~= "file" then return fail("the downloaded AppImage is absent", "download") end
			local started = deps.digest.sha256(run.stage_path, { timeout_ms = deps.timeouts.hash_ms, owner = deps.owner },
				function(digest, digest_error)
					if not alive() then return end
					if type(digest) ~= "string" then return fail(digest_error or "the digest failed", "verify") end
					if digest:lower() ~= expected then
						return fail("the downloaded AppImage does not match its published SHA-256", "verify")
					end
					local accepted, message = deps.gate.decide({ size = info.size, sha256 = digest:lower() },
						signature_text, signature_error, release.signature_required == true)
					if accepted ~= true then return fail(message or "update signature refused", "signature") end
					if not looks_like_appimage(run.stage_path) then
						return fail("the verified file is not an AppImage", "verify")
					end
					if fs.chmod(run.stage_path, stage_mode(target.mode)) ~= true then
						return fail("the staged AppImage could not be made executable", "verify")
					end
					-- Durable before the swap: a power loss must not publish a
					-- name whose bytes are still in the page cache.
					local fd = fs.open(run.stage_path, "r+", 0)
					if not fd or fs.fsync(fd) ~= true then
						if fd then fs.close(fd) end
						return fail("the staged AppImage could not be flushed", "verify")
					end
					fs.close(fd)
					finish({ path = run.stage_path, target = target, tag = release.tag, sha256 = digest:lower(),
						size = info.size })
				end)
			if started ~= true then fail("the AppImage digest could not start", "verify") end
		end

		local function download(expected, signature_text, signature_error)
			if not alive() then return end
			if type(on_progress) == "function" and deps.timer then
				run.ticker = deps.timer.every(M.PROGRESS_INTERVAL_SEC, function()
					local info = alive() and fs.stat(run.stage_path) or nil
					if info and info.type == "file" then pcall(on_progress, info.size) end
				end)
			end
			local dispatched = deps.http.download(release.download_url, deps.headers, run.stage_path, {
				timeout_ms = deps.timeouts.download_ms, max_download_bytes = deps.max_download_bytes,
				owner = deps.owner, https_only = true,
			}, function(result)
				if not alive() then return end
				stop_ticker(run)
				if type(result) ~= "table" or result.ok ~= true then
					return fail(type(result) == "table" and result.error or "AppImage request failed", "download")
				end
				verify_download(expected, signature_text, signature_error)
			end)
			if dispatched ~= true then fail("the AppImage request was not dispatched", "download") end
		end

		local function after_checksum(expected)
			if not alive() then return end
			if type(release.signature_url) ~= "string" or release.signature_url == "" then
				return download(expected, nil, nil)
			end
			-- A failed signature fetch is not a transfer failure: the gate decides
			-- what no signature means under the policy's enforcement.
			local started = deps.http.get(release.signature_url, deps.headers, {
				timeout_ms = deps.timeouts.checksum_ms, max_body_bytes = deps.gate.max_body_bytes,
				owner = deps.owner, https_only = true, follow_redirects = true,
			}, function(result)
				if not alive() then return end
				if type(result) == "table" and result.ok == true and type(result.body) == "string" then
					download(expected, result.body, nil)
				else
					download(expected, nil, type(result) == "table" and result.error or "signature request failed")
				end
			end)
			if started ~= true then download(expected, nil, "signature request was not dispatched") end
		end

		local started = deps.http.get(release.checksum_url, deps.headers, {
			timeout_ms = deps.timeouts.checksum_ms, max_body_bytes = deps.max_checksum_bytes or 4096,
			owner = deps.owner, https_only = true, follow_redirects = true,
		}, function(result)
			if not alive() then return end
			if type(result) ~= "table" or result.ok ~= true then
				return fail(type(result) == "table" and result.error or "checksum request failed", "download")
			end
			local expected, parse_error = deps.parse_checksum(result.body)
			if type(expected) ~= "string" then return fail(parse_error or "checksum record refused", "verify") end
			after_checksum(expected)
		end)
		if started ~= true then fail("the checksum request was not dispatched", "download") end
		return started == true
	end

	--- Swaps the staged file over the target, keeping the previous file.
	--- @param staged table The record stage() delivered.
	--- @return boolean installed
	--- @return string|nil detail The refusal in words.
	function updater.commit(staged)
		if type(staged) ~= "table" or type(staged.path) ~= "string" or type(staged.target) ~= "table" then
			return false, "no staged AppImage"
		end
		local target = staged.target
		local function refuse(message)
			discard_path(staged.path)
			return false, message
		end
		local now = fs.lstat(target.path)
		if type(now) ~= "table" or now.type ~= "file" or now.dev ~= target.device or now.ino ~= target.inode then
			return refuse("the AppImage file changed while the update was staged")
		end
		local stage = fs.stat(staged.path)
		if type(stage) ~= "table" or stage.type ~= "file" or stage.size ~= staged.size then
			return refuse("the staged AppImage changed before the swap")
		end
		local backup = target.path .. M.BACKUP_SUFFIX
		local removed, remove_error, remove_name = fs.unlink(backup)
		if not removed and remove_name ~= "ENOENT" then
			return refuse("the previous backup " .. backup .. " could not be replaced: " .. tostring(remove_error))
		end
		local linked, link_error = fs.link(target.path, backup)
		if not linked then return refuse("the previous AppImage could not be kept: " .. tostring(link_error)) end
		local renamed, rename_error = fs.rename(staged.path, target.path)
		if not renamed then
			discard_path(backup)
			return refuse("the AppImage could not be replaced: " .. tostring(rename_error))
		end
		-- The new name is durable once its folder is.
		local directory = fs.open(target.directory, "r", 0)
		if directory then fs.fsync(directory); fs.close(directory) end
		Log.success(tag, "AppImage %s replaced by %s (the previous file stays as %s).", target.path, staged.tag, backup)
		return true
	end

	return updater
end

return M
