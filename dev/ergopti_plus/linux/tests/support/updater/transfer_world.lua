--- tests/support/updater/transfer_world.lua

--- ==============================================================================
--- MODULE: Archive Transfer World
--- DESCRIPTION:
--- The download transaction over modeled ports: a clock the test sets, HTTP and
--- artifact children that answer and settle only when told to, and a record of
--- every request and native call. Each port can be made to misbehave.
--- ==============================================================================

local Transfer = require("updater.engine.archive_transfer")

local M = {}

M.TAG = "v1.2.3"
M.ARCHIVE_URL = "https://release.invalid/archive"
M.CHECKSUM_URL = "https://release.invalid/checksum"
M.SIGNATURE_URL = "https://release.invalid/signature"
M.BODY = "literal-checksum-record"
M.DIGEST = string.rep("a", 64)

-- The phase ceilings every case times against, in milliseconds.
M.CHECKSUM_MS, M.ARCHIVE_MS, M.HASH_MS, M.IDLE_MS = 15000, 300000, 20000, 60000

--- @return table defaults A fresh, valid updater defaults table.
function M.defaults()
	return { archive_transfer = { schema_version = 1,
		phase_timeout_ms = { checksum = M.CHECKSUM_MS, archive = M.ARCHIVE_MS, hash = M.HASH_MS },
		archive_idle_timeout_ms = M.IDLE_MS } }
end

--- A child that answers when replied to and settles when acknowledged.
local function child(h, kind, done)
	local work = { physical = false, listeners = {}, cancels = 0 }
	local operation = { started = true }
	function operation:is_settled()
		if work.probe then work.probe() end
		return work.physical
	end
	function operation:request_cancel() work.cancels = work.cancels + 1; return true end
	function operation:on_settled(listener) work.listeners[#work.listeners + 1] = listener; return true end
	work.operation = operation
	function work.reply(result, completion) done(result, completion) end
	function work.ack()
		work.physical = true
		for _, listener in ipairs(work.listeners) do listener() end
	end
	--- Answers, then settles: the order of a well-behaved owner.
	function work.finish(result, completion) work.reply(result, completion); work.ack() end
	h.children[kind] = work
	if h.shape[kind] then return h.shape[kind](operation, work, done) end
	return operation
end

local function http_ports(h)
	return {
		get_owned = function(url, headers, options, done)
			local kind = url == M.SIGNATURE_URL and "signature" or "checksum"
			h.requests[kind] = { url = url, headers = headers, options = options }
			return child(h, kind, done)
		end,
		download_output_owned = function(url, headers, output, options, done)
			h.requests.archive = { url = url, headers = headers, options = options, output = output }
			return child(h, "archive", done)
		end,
	}
end

local function artifact_ports(h)
	return {
		reserve_transfer = function(meta, token, lineage, current, deadline)
			h.reservation = { meta = meta, token = token, lineage = lineage, current = current, deadline = deadline }
			if h.hooks.reserve then return h.hooks.reserve(h) end
			return h.artifact, h.target
		end,
		bind_checksum = function(brand, expected)
			h.bound = { brand = brand, expected = expected }
			if h.hooks.bind then return h.hooks.bind(h) end
			return true
		end,
		seal_and_adopt = function(brand, completion, expected, deadline, done)
			h.adoption = { brand = brand, completion = completion, expected = expected, deadline = deadline }
			return child(h, "adoption", function(result) done(result.path, result.error, result.receipt) end)
		end,
		sealed_size = function(brand)
			if h.hooks.size then return h.hooks.size(brand) end
			return 4096
		end,
		cancel_transfer = function(brand) h.retired[#h.retired + 1] = brand; return true end,
		transfer_settled = function(brand)
			assert(brand == h.artifact, "only the reserved artifact is asked")
			if h.hooks.artifact_settled then return h.hooks.artifact_settled(h) end
			return h.artifact_physical
		end,
		on_transfer_settled = function(_, listener)
			h.artifact_listener = listener
			if h.hooks.artifact_observe then return h.hooks.artifact_observe(h) end
			return true
		end,
	}
end

--- @param setup table|nil { hooks, shape, ports = function(ports) }
--- @return table h The world; h.factory is the built factory, or nil when refused.
function M.new(setup)
	setup = setup or {}
	local h = { now = 1000, ticks = {}, active = true, artifact_physical = true,
		artifact = {}, target = {}, children = {}, requests = {}, retired = {}, callbacks = {},
		hooks = setup.hooks or {}, shape = setup.shape or {} }
	local ports = {
		--- Queued observations first, so a case can move time between two reads.
		clock = function()
			local queued = table.remove(h.ticks, 1)
			if queued then h.now = queued end
			return h.now
		end,
		current = function(token)
			h.asked = token
			if h.hooks.current then return h.hooks.current(h) end
			return h.active
		end,
		defaults = M.defaults(),
		headers = { ["User-Agent"] = "fixture" },
		owner = "fixture-owner",
		max_download_bytes = 9000,
		max_checksum_bytes = 90,
		parse_checksum = function(body)
			if h.hooks.parse then return h.hooks.parse(body) end
			assert(body == M.BODY)
			return M.DIGEST
		end,
		http = http_ports(h),
		artifact = artifact_ports(h),
	}
	if setup.ports then setup.ports(ports) end
	h.ports = ports
	h.factory = Transfer.new(ports)
	return h
end

--- @return table release A complete release, with the given fields replaced.
function M.release(fields)
	local release = { tag = M.TAG, download_url = M.ARCHIVE_URL, checksum_url = M.CHECKSUM_URL }
	for key, value in pairs(fields or {}) do release[key] = value end
	return release
end

--- Starts one transfer whose callback is recorded.
--- @return table h
function M.start(setup, fields)
	local h = M.new(setup)
	h.operation = h.factory:start(M.release(fields), function(...)
		h.callbacks[#h.callbacks + 1] = { n = select("#", ...), ... }
	end)
	return h
end

--- Carries a started transfer up to the archive request.
function M.checksum(h)
	h.children.checksum.finish({ ok = true, body = M.BODY })
	return h
end

--- Carries a started transfer up to the adoption request.
function M.archive(h)
	M.checksum(h)
	h.completion = {}
	h.children.archive.finish({ ok = true }, h.completion)
	return h
end

--- Carries a started transfer to its end.
function M.complete(h)
	M.archive(h)
	h.children.adoption.finish({ path = "/fixture/archive" })
	return h
end

return M
