--- tests/support/core/rsa_key_writer.lua

--- ==============================================================================
--- MODULE: RSA Key Writer
--- DESCRIPTION:
--- Writes private keys from their integers, so a test can make one field, one
--- tag or one length of a key wrong, and reads them through the RSA signer.
--- ==============================================================================

local M = {}

local Base64 = require("core.lifecycle.engine.compat.base64")
local Rsa = require("core.crypto.engine.rsa_pkcs1")

-- p = 3, q = 2^2047 + 1919: a modulus of 2049 bits
M.TINY_PRIME = {
	n = "0180" .. string.rep("00", 253) .. "167d",
	e = "010001",
	p = "03",
	q = "0080" .. string.rep("00", 253) .. "077f",
	dp = "01",
	dq = "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb0344fcbb03"
		.. "44fcbb0344fcbb0344fcbb0344fcbf0d",
	qinv = "01",
}

-- The fields of a PKCS#1 key, in order, after its version
M.FIELDS = { "n", "e", "d", "p", "q", "dp", "dq", "qinv" }

--- Raw bytes of a hexadecimal string.
--- @param text string
--- @return string
function M.unhex(text)
	return (text:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

--- One DER element, its length in the shortest form unless one is given.
--- @param tag integer
--- @param content string
--- @param length string|nil The raw length bytes, to write another form.
--- @return string
function M.der(tag, content, length)
	local size = #content
	if not length then
		if size < 128 then length = string.char(size)
		elseif size < 256 then length = "\129" .. string.char(size)
		elseif size < 65536 then length = "\130" .. string.char(math.floor(size / 256), size % 256)
		else length = "\131" .. string.char(math.floor(size / 65536), math.floor(size / 256) % 256, size % 256) end
	end
	return string.char(tag) .. length .. content
end

--- The nine INTEGER elements of a PKCS#1 key, with some fields replaced.
--- @param key table Hexadecimal fields; d is unused by the signer.
--- @param changes table|nil Field name to other hexadecimal bytes.
--- @return table elements
function M.integers(key, changes)
	local elements = { M.der(2, "\0") }
	for _, name in ipairs(M.FIELDS) do
		elements[#elements + 1] = M.der(2, M.unhex(changes and changes[name] or key[name] or "01"))
	end
	return elements
end

--- A PEM block.
--- @param label string
--- @param bytes string
--- @return string
function M.pem(label, bytes)
	return "-----BEGIN " .. label .. "-----\n" .. Base64.encode(bytes) .. "\n-----END " .. label .. "-----\n"
end

--- Reads a PKCS#1 key written from DER elements.
--- @param elements table
--- @return table|nil key
--- @return string|nil reason
function M.read_elements(elements)
	return Rsa.read_private_key(M.pem("RSA PRIVATE KEY", M.der(0x30, table.concat(elements))))
end

--- Reads a key with some fields replaced.
--- @param key table
--- @param changes table|nil
--- @return table|nil key
--- @return string|nil reason
function M.read(key, changes) return M.read_elements(M.integers(key, changes)) end

return M
