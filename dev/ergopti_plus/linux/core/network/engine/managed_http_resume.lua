--- core/network/engine/managed_http_resume.lua

--- ==============================================================================
--- MODULE: Managed Download Resumption
--- DESCRIPTION:
--- Reads one failed curl transfer of a file for the shared download retry
--- policy, and prepares the file for the attempt the policy grants. The managed
--- coordinator keeps the operation, its deadline and its cancellation; the
--- caller keeps the final hash check.
---
--- FEATURES & RATIONALE:
--- 1. Each attempt looks the route up again and starts from the first URL: a
---    release link signed for minutes and a proxy both change meanwhile.
--- 2. The body of a refused answer (a busy server's page) is not a part of the
---    file: the file goes back to the bytes the attempt started with.
--- 3. A file whose bytes cannot be placed again is not guessed: no retry.
--- ==============================================================================

local M = {}
local Retry = require("core.network.engine.download_retry")

-- curl's own exit codes (man curl, EXIT CODES).
local EXIT_WRITE_ERROR, EXIT_RANGE_REFUSED, EXIT_TOO_LARGE = 23, 33, 63
-- Certificate and TLS trust refusals: another attempt meets the same one.
local CERTIFICATE_EXITS = { [51] = true, [58] = true, [59] = true, [60] = true, [66] = true,
	[77] = true, [82] = true, [83] = true, [90] = true, [91] = true }
local HTTP_OK, HTTP_PARTIAL, HTTP_REDIRECTION, HTTP_REFUSED, HTTP_RANGE_NOT_SATISFIABLE = 200, 206, 300, 400, 416

-- The size of a file curl writes itself, and its cut back to a size.
local files = {}
function files.size(path)
	local info = require("luv").fs_lstat(path)
	return info and info.type == "file" and info.size or nil
end
function files.cut(path, length)
	local uv = require("luv")
	local descriptor = uv.fs_open(path, "r+", 384) -- 0600.
	if not descriptor then return false end
	local cut = uv.fs_ftruncate(descriptor, length)
	return uv.fs_close(descriptor) == true and cut == true
end

--- Whether an operation writes one file of a known size.
local function applies(record)
	local options = record.options
	return type(options.max_download_bytes) == "number"
		and (options.output_target ~= nil or type(options.output_path) == "string")
end

--- Why no other attempt can mend this exit, or nil.
local function lasting_reason(receipt)
	if receipt.curl_exit == nil or receipt.curl_exit == EXIT_WRITE_ERROR then return "file" end
	if type(receipt.stage) == "string" and receipt.stage:find("^file_") then return "file" end
	if CERTIFICATE_EXITS[receipt.curl_exit] then return "certificate" end
	return receipt.curl_exit == EXIT_TOO_LARGE and "integrity" or nil
end

--- Reads one failed transfer as the shared policy words it.
--- @param base number The bytes the attempt started after.
--- @param bytes number The bytes the file holds now.
local function read_failure(result, base, bytes)
	local receipt = type(result.failure_receipt) == "table" and result.failure_receipt or {}
	local status = result.status or 0
	local answered = status >= HTTP_OK and status < HTTP_REDIRECTION
	-- curl refuses the page of a busy server the same way: its status decides.
	local no_ranges = status == HTTP_RANGE_NOT_SATISFIABLE
		or receipt.curl_exit == EXIT_RANGE_REFUSED and status < HTTP_REFUSED
	return { received = answered and bytes or base, answered = answered or no_ranges,
		status = (answered or no_ranges) and 0 or status, ranges = not no_ranges, reason = lasting_reason(receipt) }
end

local Resume = {}
Resume.__index = Resume

--- Owns the resumption of the coordinator's downloads.
--- @param ports table { policy() -> table, output, pause(ms, callback) -> child, warn(text) }
--- @return table resume
function M.new(ports) return setmetatable({ ports = ports }, Resume) end

--- The shipped policy, read at the first download.
function Resume:policy()
	self.shipped = self.shipped or self.ports.policy()
	return self.shipped
end

--- Bounds the silence of a file's stream; another request keeps its own bound.
function Resume:bound(record, options)
	if applies(record) and options.receive_idle_timeout_ms == nil then
		options.receive_idle_timeout_ms = self:policy().idle_timeout_ms
	end
	if options.output_path and record.resume_from then options.resume_from = record.resume_from end
end

--- The bytes the last attempt started after, and those the file holds now.
function Resume:held(record)
	local target = record.options.output_target
	if target ~= nil then return self.ports.output.base(target), self.ports.output.bytes(target) end
	return record.resume_from or 0, files.size(record.options.output_path) or 0
end

--- Asks the policy about one failed transfer, changing nothing.
--- @return table|nil answer { delay_ms, offset, disposition, successor }
function Resume:answer(record, result)
	if not applies(record) or type(result) ~= "table" or result.ok ~= false then return nil end
	local base, bytes = self:held(record)
	if not base or not bytes then return nil end
	local state = record.retry_state or Retry.new(self:policy(), record.options.max_download_bytes)
	local granted, successor = Retry.next(state, read_failure(result, base, bytes))
	if not granted then return nil end
	local disposition = granted.offset == 0 and "restart" or granted.offset == bytes and "resume" or "rewind"
	return { delay_ms = granted.delay_ms, offset = granted.offset, disposition = disposition, successor = successor }
end

--- Prepares a file curl writes itself; an owned output is moved on by its lease.
--- @return boolean ready
function Resume:place(record, answer)
	if answer.disposition == "rewind" and not files.cut(record.options.output_path, answer.offset) then return false end
	record.resume_from = answer.offset
	return true
end

--- Records the granted attempt and starts its wait.
--- @return table child The wait, owned as every other stage's child.
function Resume:wait(record, answer, callback)
	record.retry_state = answer.successor
	self.ports.warn(string.format("A download was interrupted after %d of %d bytes: attempt %d in %d s, from byte %d.",
		answer.successor.best, record.options.max_download_bytes, answer.successor.attempts + 1,
		math.floor(answer.delay_ms / 1000), answer.offset))
	local timer = self.ports.pause(answer.delay_ms, callback)
	local child = { started = timer.started }
	function child:is_settled() return timer:is_settled() end
	function child:on_settled(listener) return timer:on_settled(listener) end
	function child:request_cancel() return timer:cancel() end
	return child
end

--- A continued file is whole: its callers know one success, 200.
function Resume:complete(record, result)
	if record.retry_state and result.ok == true and result.status == HTTP_PARTIAL then result.status = HTTP_OK end
end

return M
