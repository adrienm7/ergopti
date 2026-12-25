--- tests/support/core/network/archive_lease.lua

--- ==============================================================================
--- MODULE: Archive Lease of the Curl Client Tests
--- DESCRIPTION:
--- A small in-memory lease stands for the file a release archive is written to:
--- the test acknowledges each write and answers each question itself.
--- ==============================================================================

local M = {}
local Ports = require("tests.support.core.network.curl_client_ports")
local OutputTarget = require("core.network.engine.http_output_target")

M.URL = "https://api.example/archive"

--- Starts one archive transfer over an in-memory lease.
--- @param config table|nil { options, native, base, admit, bind, bound, on_cancel }
--- @return table h { client, state, lease, target, ticket, operation, results, notices, input, writes, cancels, eofs }
function M.start(config)
	config = config or {}
	local h = { results = {}, notices = {}, writes = {}, cancels = 0, eofs = 0, ticket = {}, admitted = true }
	h.client, h.state = Ports.client(config.native)
	local lease = {}
	function lease:bind_input(_, producer, input)
		h.producer, h.input = producer, input
		if config.bound then config.bound(producer) end
		return config.bind ~= false
	end
	function lease:write(_, chunk, acknowledge) h.writes[#h.writes + 1] = { chunk = chunk, ack = acknowledge }; return true end
	function lease:write_pending() return false end
	function lease:resume_admit(_, final)
		if config.admit then config.admit(h) end
		return h.admitted and (final == nil or final() == true)
	end
	function lease:eof() h.eofs = h.eofs + 1; return true end
	function lease:cancel()
		h.cancels = h.cancels + 1
		if config.on_cancel and h.cancels == 1 then config.on_cancel(h) end
	end
	function lease:failure() return h.failure end
	function lease:bytes() return 0 end
	function lease:on_settled() return true end
	if config.base then lease.base = function() return config.base end end
	h.target = assert(OutputTarget.create(lease, h.ticket))
	h.options = { method = "GET", buffered = false, timeout_ms = 1000, max_download_bytes = 10, output_target = h.target,
		on_native_terminal = function(result) h.notices[#h.notices + 1] = result end }
	for key, value in pairs(config.options or {}) do if value == "<absent>" then h.options[key] = nil else h.options[key] = value end end
	h.operation = h.client.dispatch_owned(M.URL, {}, config.body, h.options, nil, function(result) h.results[#h.results + 1] = result end)
	return h
end

--- Ends curl after its whole answer.
--- @param h table
--- @param code string|nil
function M.finish(h, code)
	h.state.stdout(nil)
	h.state.stderr("\nERGOPTI_HTTP_STATUS:" .. (code or "200") .. "\n"); h.state.stderr(nil)
	h.state.exit(0)
end

return M
