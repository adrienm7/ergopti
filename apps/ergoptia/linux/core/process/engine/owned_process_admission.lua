--- core/process/engine/owned_process_admission.lua

--- ==============================================================================
--- MODULE: Owned Process Admission
--- DESCRIPTION:
--- The three questions the owned process adapter asks before it goes on: did
--- libuv accept the call, does the caller still authorize the request, and has
--- the child's input settled. Each answers a literal true only on an explicit
--- acknowledgement, never on a missing answer or a raised error.
--- ==============================================================================

local M = {}

--- Admits a native operation's success return without accepting an error.
--- @param fn function
--- @param ... any
--- @return boolean
function M.accepted(fn, ...)
	local ok, result, err = pcall(fn, ...)
	return ok and (result == 0 or result == true) and err == nil
end

--- Requires optional originating-source admission to acknowledge literal true.
--- @param request table
--- @return boolean
function M.authorized(request)
	if request.cancelled or request.terminal then return false end
	if request.options.authorized == nil then return true end
	local ok, value = pcall(request.options.authorized)
	return ok and value == true
end

--- Whether the child's input owner, when it has one, has finished with its source.
--- @param request table
--- @return boolean
function M.stdin_settled(request)
	local input = request.stdin_owner
	if not input then return true end
	local called, ack = pcall(input.is_settled, input.source)
	return called and ack == true and request.stdin_owner == input
end

return M
