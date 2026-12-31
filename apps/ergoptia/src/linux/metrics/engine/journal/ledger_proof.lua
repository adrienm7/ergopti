--- metrics/engine/journal/ledger_proof.lua

--- ==============================================================================
--- MODULE: Proof Of An Imported Ledger Prefix (Linux)
--- DESCRIPTION:
--- Proves, a bounded slice per call, that a ledger still starts with the bytes its
--- rows were taken from, and keeps the digest of what was proved so that the next
--- slice continues it.
--- ==============================================================================

local M = {}

local DIGEST_PATTERN = "^" .. string.rep("%x", 64) .. "$"

--- What tells one state of a file from another.
local function identity_of(stat)
	return string.format("%s:%s:%s", tostring(stat.ino), tostring(stat.size), tostring(stat.mtime))
end

--- @param opts table { read_range(path, offset, length) -> string|nil,
---   digest_stream fun():table|nil, step_bytes fun():integer }
--- @return table proof
function M.new(opts)
	local self = {}
	-- Per device: the verified prefix { identity, offset, stream } and the
	-- verification in progress { identity, offset, stream, target, digest }.
	local verified, verifying = {}, {}

	--- Records a prefix whose digest is known.
	--- @return string state "proved"
	function self.record(device_id, stat, offset, stream)
		verified[device_id] = { identity = identity_of(stat), offset = offset, stream = stream }
		return "proved"
	end

	--- The digest stream of the proved prefix.
	function self.stream(device_id) return verified[device_id].stream end

	--- The verification to continue, or a new one; nil when no digest can be made.
	local function job_of(device_id, identity, offset, digest)
		local job = verifying[device_id]
		if job and job.identity == identity and job.target == offset and job.digest == digest then return job end
		local stream = opts.digest_stream()
		if not stream then return nil end
		job = { identity = identity, target = offset, digest = digest, offset = 0, stream = stream }
		verifying[device_id] = job
		return job
	end

	--- Proves the committed prefix, a bounded slice per call.
	--- @return string state "proved", "more", "replay" (from byte 0) or "failed".
	function self.prove(device_id, path, stat, offset, digest)
		local identity, known = identity_of(stat), verified[device_id]
		if known and known.identity == identity and known.offset == offset then return "proved" end
		if offset == 0 then
			local stream = opts.digest_stream()
			if not stream then return "failed" end
			return self.record(device_id, stat, 0, stream)
		end
		if offset > stat.size or type(digest) ~= "string" or not digest:match(DIGEST_PATTERN) then return "replay" end
		local job = job_of(device_id, identity, offset, digest)
		if not job then return "failed" end
		local length = math.min(opts.step_bytes(), job.target - job.offset)
		local bytes = opts.read_range(path, job.offset, length)
		if type(bytes) ~= "string" or #bytes ~= length or not job.stream.update(bytes) then
			verifying[device_id] = nil
			return "failed"
		end
		job.offset = job.offset + length
		if job.offset < job.target then return "more" end
		verifying[device_id] = nil
		if job.stream.digest() ~= digest:lower() then return "replay" end
		return self.record(device_id, stat, offset, job.stream)
	end

	--- Forgets what was proved and starts from byte 0.
	--- @return string state As prove() answers.
	function self.restart(device_id, path, stat)
		verified[device_id], verifying[device_id] = nil, nil
		return self.prove(device_id, path, stat, 0, nil)
	end

	return self
end

return M
