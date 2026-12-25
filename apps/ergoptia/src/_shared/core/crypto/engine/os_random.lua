--- _shared/core/crypto/engine/os_random.lua

--- ==============================================================================
--- MODULE: Operating System Random Numbers
--- DESCRIPTION:
--- Bytes and bounded integers from the kernel's cryptographic generator
--- (`/dev/urandom`), for the texts nobody may guess: the passwords and the
--- identifiers of a hotstring template. macOS and Linux share it; Windows asks
--- its own generator in windows/hotstrings/adapters/template_desktop.ahk.
---
--- FEATURES & RATIONALE:
--- 1. No fallback: when the kernel gives nothing the answer is nil and the
---    caller refuses, never a weaker generator.
--- 2. Unbiased: a draw outside the largest multiple of the range is thrown away,
---    so every value has the same chance.
--- ==============================================================================

local M = {}

local SOURCE = "/dev/urandom"
local INTEGER_BYTES = 6
local INTEGER_RANGE = 256 ^ INTEGER_BYTES

--- Reads bytes from the kernel's generator.
--- @param count integer
--- @param open function|nil The opener, `io.open` by default (a test seam).
--- @return string|nil bytes nil when the generator cannot be read.
function M.bytes(count, open)
	local handle = (open or io.open)(SOURCE, "rb")
	if not handle then return nil end
	local bytes = handle:read(count)
	handle:close()
	return type(bytes) == "string" and #bytes == count and bytes or nil
end

--- Draws an integer in [low, high], inclusive; at most INTEGER_RANGE values.
--- @param low integer
--- @param high integer
--- @param open function|nil See `bytes`.
--- @return integer|nil value nil when the generator cannot be read.
function M.integer(low, high, open)
	assert(high >= low, "a random range must not be empty")
	local span = high - low + 1
	-- A wider range leaves no draw to keep: the loop below would never end.
	assert(span <= INTEGER_RANGE, "a random range must not be wider than the random bytes")
	local limit = INTEGER_RANGE - INTEGER_RANGE % span
	while true do
		local bytes = M.bytes(INTEGER_BYTES, open)
		if not bytes then return nil end
		local value = 0
		for index = 1, INTEGER_BYTES do value = value * 256 + bytes:byte(index) end
		if value < limit then return low + math.floor(value % span) end
	end
end

return M
