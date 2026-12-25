--- metrics/engine/journal/ledger_publication.lua

--- ==============================================================================
--- MODULE: Ledger Publication (Linux)
--- DESCRIPTION:
--- Puts a regenerated data.sql in the place of the old one once it is whole on
--- disk: flushed, read back from its first byte, renamed, and its folder flushed.
---
--- FEATURES & RATIONALE:
--- 1. No flush, no rename. A rename can reach the disk before the bytes it names,
---    and a power cut then leaves an empty ledger that every synced machine reads.
--- 2. The whole file is hashed again and compared with a digest taken from the
---    text in memory, so a block lost anywhere refuses the file.
--- 3. The flush runs off the event loop and the read is cut into bounded slices:
---    the same loop delivers the keys.
--- 4. A refused folder flush is no failure: some network file systems have none,
---    and the new ledger is already in place. A rename that a power cut undoes
---    brings the old size back, which regenerates the file.
--- ==============================================================================

local M = {}

local Timings = require("core.timing.engine.timings")

--- Bytes read back per step ([limits] ledger_verify_step_bytes).
M.VERIFY_BYTES_PER_STEP = Timings.count("limits", "ledger_verify_step_bytes")

--- Starts the publication of one file being written.
--- @param options table {
---   source string: the new file, destination string, folder string,
---   digest_stream fun():table|nil,string|nil: a streaming digest,
---   fs { sync fun(path, done fun(ok:boolean)), read_range fun(path, offset, length):string|nil,
---        rename fun(source, destination):boolean } }
--- @return table|nil publication { append, step }
--- @return string|nil reason
function M.new(options)
	local fs = options.fs
	local expected, reason = options.digest_stream()
	if not expected then return nil, reason or "no streaming digest" end
	local found
	found, reason = options.digest_stream()
	if not found then return nil, reason or "no streaming digest" end
	local self, offset = {}, 0
	-- The flushes: nil, "pending", "done" or "failed"
	local flush, folder_flush, renamed = nil, nil, false

	--- Records text just appended to the new file.
	--- @param text string
	--- @return boolean ok
	function self.append(text) return expected.update(text) end

	--- Reads the next slice back.
	--- @return string status "more", "done" or "failed"
	local function read_back(size)
		local length = math.min(M.VERIFY_BYTES_PER_STEP, size - offset)
		if length > 0 then
			local bytes = fs.read_range(options.source, offset, length)
			if type(bytes) ~= "string" or #bytes ~= length or not found.update(bytes) then return "failed" end
			offset = offset + length
		end
		if offset < size then return "more" end
		local digest = expected.digest()
		return digest ~= nil and digest == found.digest() and "done" or "failed"
	end

	--- Goes one step further; call it again until it is done.
	--- @param size integer Bytes of the finished file.
	--- @return string status "more", "done" or "failed"
	--- @return string|nil reason
	function self.step(size)
		if renamed then return folder_flush == "pending" and "more" or "done" end
		if flush == nil then
			flush = "pending"
			fs.sync(options.source, function(ok) flush = ok and "done" or "failed" end)
		end
		if flush == "failed" then return "failed", "the regenerated ledger could not be flushed to disk" end
		if flush == "pending" then return "more" end
		local status = read_back(size)
		if status == "more" then return "more" end
		if status == "failed" then return "failed", "the regenerated ledger is not what was written" end
		if not fs.rename(options.source, options.destination) then
			return "failed", "cannot publish the regenerated ledger"
		end
		renamed, folder_flush = true, "pending"
		fs.sync(options.folder, function() folder_flush = "done" end)
		return folder_flush == "pending" and "more" or "done"
	end

	return self
end

--- Flushes a file or a folder to disk, off the event loop.
--- @param path string
--- @param done function (ok) Called once, possibly before this returns.
function M.sync(path, done)
	local uv = require("luv")
	local called, descriptor = pcall(uv.fs_open, path, "r", 0)
	if not called or not descriptor then return done(false) end
	local started, request = pcall(uv.fs_fsync, descriptor, function(failure)
		local closed = uv.fs_close(descriptor)
		done(failure == nil and closed == true)
	end)
	if not started or not request then
		uv.fs_close(descriptor)
		done(false)
	end
end

return M
