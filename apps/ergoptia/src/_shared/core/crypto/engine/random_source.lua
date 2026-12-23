--- _shared/core/crypto/engine/random_source.lua

--- ==============================================================================
--- MODULE: Random Source (Shared)
--- DESCRIPTION:
--- Bytes from the kernel's random generator, for keys, IVs and tokens, on macOS
--- and Linux: neither runtime's Lua exposes one, and math.random is predictable.
--- ==============================================================================

local M = {}

--- Reads random bytes.
--- @param count integer At least 1.
--- @return string|nil bytes Exactly `count` bytes, nil when the source failed.
function M.bytes(count)
	local handle = io.open("/dev/urandom", "rb")
	if not handle then return nil end
	local bytes = handle:read(count)
	handle:close()
	if type(bytes) ~= "string" or #bytes ~= count then return nil end
	return bytes
end

return M
